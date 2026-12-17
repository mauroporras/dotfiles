#!/bin/bash
# Renders the Claude Code statusline. Runs on every prompt, so:
#   - never block (no network calls, no unbounded subprocesses)
#   - never write to stderr (terminals show it)
#   - never exit non-zero (parent treats that as render failure)
# These constraints explain the `2>/dev/null` everywhere, the `// 0` jq
# defaults, and why `set -e`/`set -u` are deliberately not used: a single
# failed sub-command should degrade one segment, not wipe the whole line.

set -o pipefail
LC_ALL=C # stable decimal separator for printf '$%.2f' across locales

SHOW_COST=false
# Off because the mode takes a long time to refresh in the statusline, so the
# indicator lags behind the real vim mode and misleads more than it helps.
SHOW_VIM_MODE=false
# Off because Claude Code's own `↯` prompt icon already shows when fast mode is on.
SHOW_FAST_MODE=false

bold='\033[1m'
italic='\033[3m'
green='\033[32m'
yellow='\033[33m'
cyan='\033[36m'
red='\033[31m'
gray='\033[90m'

# Truecolor values from the lualine `codedark` theme, so the mode reads the same
# as the neovim statusline.
vim_normal_color='\033[38;2;96;139;78m'
vim_insert_color='\033[38;2;86;156;214m'
vim_visual_color='\033[38;2;197;134;192m'
reset='\033[0m'

# Splits a meter's percentage from its countdown (`12%·2h19m`) without adding
# width, leaving plain spaces to mean "next segment".
value_separator="·"

# Marks a slot whose value isn't available yet, so the segment keeps its place
# on the line instead of vanishing and shifting the rest.
placeholder="➖"

# Shared by every on/off toggle segment so their renders can't drift apart.
enabled_icon="🟢"
disabled_icon="⚪️"

# Each icon is rendered twice, once with a value and once as the `placeholder`
# fallback, so one definition keeps the two forms identical.
focus_mode_icon="🧘🏻‍♂️"
seven_day_icon="🗓️"
repo_icon="📦"
worktree_icon="🌳"
pr_icon="🔀"
session_icon="🏷️"
session_id_icon="🆔"

input=$(cat)

# Validate once up front: if the harness ever pipes us malformed or empty input,
# fall back to an empty object so each downstream `jq` call doesn't spew
# "parse error" to stderr.
if ! printf '%s' "$input" | jq -e . > /dev/null 2>&1; then
    input='{}'
fi

current_dir=$(echo "$input" | jq -r '.workspace.current_dir')
project_dir=$(echo "$input" | jq -r '.workspace.project_dir // empty')
# The launch dir stays put while `current_dir` follows every `cd`. `project_dir`
# can be absent, in which case the current dir is the only root we know of.
root_dir=${project_dir:-$current_dir}

# Compares full paths because two clones can share a basename, and a `cd` between
# them must still raise the alert.
is_outside_root_dir=false
if [[ "$current_dir" != "$root_dir" ]]; then
    is_outside_root_dir=true
fi

# Two worktree signals exist, and they differ in scope: `worktree.*` is only set
# while Claude Code itself runs a worktree session (EnterWorktree, --worktree),
# whereas `workspace.git_worktree` is set for any linked `git worktree add` tree.
# Prefer the session one (it also carries the path) and fall back to the plain
# one, so the segment fires whichever way the second working directory came about.
{
    read -r worktree_session_name
    read -r worktree_session_path
    read -r git_worktree_name
} < <(
    echo "$input" | jq -r '.worktree.name // "", .worktree.path // "", .workspace.git_worktree // ""'
)

worktree_name="${worktree_session_name:-$git_worktree_name}"
worktree_path="${worktree_session_path:-$current_dir}"

model=$(echo "$input" | jq -r '.model.display_name')
# The "/1M" context segment already conveys the 1M window, so drop the suffix.
model=${model% (1M context)}
effort_level=$(echo "$input" | jq -r '.effort.level // "?"')

# Shared by the session and subagent effort markers so the two can't drift apart.
# Unknown levels pass through unchanged so a new level still shows something.
format_effort_level() {
    local label

    case "$1" in
    max) label="Max" ;;
    xhigh) label="XHigh" ;;
    high) label="High" ;;
    medium) label="Medium" ;;
    low) label="Low" ;;
    *) label="$1" ;;
    esac

    local color
    color=$(effort_level_color "$1")

    local retval="${color}${label}${reset}"

    printf '%s' "$retval"
}

# Medium is the expected level for both session and subagents, so only a
# different one gets color and stands out.
effort_level_color() {
    local retval=""
    local is_expected_level=false
    if [[ "$1" == "medium" ]]; then
        is_expected_level=true
    fi

    if [[ "$is_expected_level" != "true" ]]; then
        retval="$cyan"
    fi

    printf '%s' "$retval"
}

effort_display=$(format_effort_level "$effort_level")

fast_mode_enabled=$(echo "$input" | jq -r '.fast_mode // false')

# The banknote flags that fast mode draws from usage credits at a higher rate.
if [[ "$fast_mode_enabled" == "true" ]]; then
    fast_mode_display="${enabled_icon}"
else
    fast_mode_display="${disabled_icon}"
fi

# The payload doesn't carry focus view, so mirror how Claude Code resolves it:
# a `viewMode` setting wins outright, and only when none is set does the
# `/focus` toggle persisted in the global config apply.
claude_config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
global_config_file="${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json"

# Mirrors Claude Code's settings merge for the scopes we can see: the last
# non-null value of user < project < local wins.
read_merged_setting() {
    local retval
    retval=$(jq -rs --arg key "$1" '[.[][$key] // empty] | last // empty' \
        "$claude_config_dir/settings.json" \
        "$root_dir/.claude/settings.json" \
        "$root_dir/.claude/settings.local.json" 2> /dev/null)

    printf '%s' "$retval"
}

# Same merge as `read_merged_setting`, but for keys under the `env` object, which
# the top-level lookup can't reach.
read_merged_env_setting() {
    local retval
    retval=$(jq -rs --arg key "$1" '[.[].env[$key]? // empty] | last // empty' \
        "$claude_config_dir/settings.json" \
        "$root_dir/.claude/settings.json" \
        "$root_dir/.claude/settings.local.json" 2> /dev/null)

    printf '%s' "$retval"
}

# Not in the payload. The inherited env var wins; the merged `env` setting is the
# fallback for when the harness didn't export it to the statusline process.
subagent_effort_level="${CLAUDE_CODE_SUBAGENT_EFFORT:-$(read_merged_env_setting CLAUDE_CODE_SUBAGENT_EFFORT)}"

view_mode=$(read_merged_setting viewMode)

is_focus_mode=false
if [[ "$view_mode" == "focus" ]]; then
    is_focus_mode=true
elif [[ -z "$view_mode" ]]; then
    is_focus_mode=$(jq -r '.briefTranscript // false' "$global_config_file" 2> /dev/null)
fi

if [[ "$is_focus_mode" == "true" ]]; then
    focus_mode_display="${enabled_icon}"
else
    focus_mode_display="${disabled_icon}"
fi

focus_mode_segment="${focus_mode_icon}${focus_mode_display}"

# Debug: uncomment to see raw input
# echo "$input" > /tmp/statusline-debug.json

# Input tokens only (fresh + cache writes + cache reads): that's what fills
# the window, and what the harness's own `used_percentage` counts.
total_input_tokens=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
context_size=$(echo "$input" | jq -r '.context_window.context_window_size // 0')
tokens_k=$((total_input_tokens / 1000))
context_k=$((context_size / 1000))

# Windows are clean multiples of 1000k (200k, 1M), so integer division is exact.
if [[ $context_k -ge 1000 ]]; then
    context_display="$((context_k / 1000))${italic}M${reset}"
else
    context_display="${context_k}${italic}k${reset}"
fi

# The payload doesn't say whether auto-compact is on: when it's off,
# `used_percentage` silently falls back to the full context window.
is_auto_compact_disabled() {
    local disable_auto_compact="${DISABLE_AUTO_COMPACT:-$(read_merged_env_setting DISABLE_AUTO_COMPACT)}"
    local disable_compact="${DISABLE_COMPACT:-$(read_merged_env_setting DISABLE_COMPACT)}"

    if [[ "$disable_auto_compact" == "1" || "$disable_compact" == "1" ]]; then
        return 0
    fi

    # `read_merged_setting` can't be used here: its `//` treats `false` as unset.
    local enabled_setting
    enabled_setting=$(jq -rs '[.[].autoCompactEnabled | select(. != null)] | last' \
        "$claude_config_dir/settings.json" \
        "$root_dir/.claude/settings.json" \
        "$root_dir/.claude/settings.local.json" 2> /dev/null)

    [[ "$enabled_setting" == "false" ]]
}

# The harness resolves the auto-compact window itself (managed settings, flags,
# and mid-session raises included), so take its number rather than re-deriving it.
# It counts against the window, and compaction fires a bit below that.
auto_compact_pct=$(echo "$input" | jq -r '.context_window.used_percentage // 0 | floor')

# Compaction fires a fixed number of tokens below the auto-compact window, not at
# a percentage of it. The docs give 400k -> 367k and 1M -> 967k, and past auto
# compactions in transcripts (`compactMetadata.preTokens`) landed at 367,138 to
# 372,115. Revisit if the meter stops landing on ~100% when compaction fires.
auto_compact_reserve_tokens=33000

# The payload has the percentage but not the window behind it, so this works
# backwards. The percentage is rounded, so a plain division would jitter on every
# turn; windows are round numbers in practice, so take the roundest one that could
# have produced it. Prints nothing while several fit (the first few percent) or
# once the percentage is clamped at 100.
infer_auto_compact_window() {
    if [[ $auto_compact_pct -lt 1 || $auto_compact_pct -ge 100 ]]; then
        return
    fi

    # The windows that round to this percentage: pct - 0.5 to pct + 0.5, doubled
    # to stay in integers.
    local lowest=$((total_input_tokens * 200 / (2 * auto_compact_pct + 1)))
    local highest=$((total_input_tokens * 200 / (2 * auto_compact_pct - 1)))

    if [[ $highest -gt $context_size ]]; then
        highest=$context_size
    fi

    local retval=""
    local step
    for step in 100000 50000 10000 1000; do
        local match_count=$((highest / step - lowest / step))

        if [[ $match_count -eq 1 ]]; then
            retval=$((highest / step * step))
        fi

        if [[ $match_count -ge 1 ]]; then
            break
        fi
    done

    printf '%s' "$retval"
}

# Fallback for the first few percent, where several windows fit the rounded
# percentage: the unrounded estimate is off by at most a few thousand tokens,
# which only matters for the progress, so the trigger display stays a placeholder.
estimate_auto_compact_window() {
    local retval=0

    if [[ $auto_compact_pct -ge 1 ]]; then
        retval=$((total_input_tokens * 100 / auto_compact_pct))
    fi

    printf '%s' "$retval"
}

# Exact token counts against the trigger, so the meter moves smoothly instead of
# stepping with the harness's rounded percentage. Deliberately not clamped: it
# reads past 100% in the turn that crosses the trigger, right before compaction.
compute_auto_compact_progress_pct() {
    local trigger_tokens=$1
    local retval=0

    if [[ $trigger_tokens -gt 0 ]]; then
        retval=$((total_input_tokens * 100 / trigger_tokens))
    fi

    printf '%s' "$retval"
}

auto_compact_window=$(infer_auto_compact_window)
auto_compact_trigger_tokens=0
if [[ -n "$auto_compact_window" ]]; then
    auto_compact_trigger_tokens=$((auto_compact_window - auto_compact_reserve_tokens))
else
    auto_compact_trigger_tokens=$(($(estimate_auto_compact_window) - auto_compact_reserve_tokens))
fi

auto_compact_progress_pct=$(compute_auto_compact_progress_pct "$auto_compact_trigger_tokens")

# Not the payload's `used_percentage`: since Claude Code 2.1.336 that counts
# against the auto-compact window, while this segment sits next to the full one.
context_pct=0
if [[ $context_size -gt 0 ]]; then
    context_pct=$((total_input_tokens * 100 / context_size))
fi

cd "$current_dir" 2> /dev/null || cd /

git_branch=""
git_branch_is_repo=false
git_branch_color=""

# Detect repo membership via rev-parse rather than `git branch --show-current`,
# which returns empty during rebase / detached HEAD and would otherwise falsely
# read as not being in a repo.
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    git_branch_is_repo=true
    current_branch=$(git branch --show-current 2> /dev/null)

    # Fallback 📦 label when the harness has no `workspace.repo` (e.g. a repo
    # that was never pushed). The common git dir is shared by all worktrees, so
    # a worktree reports the main repo's name rather than its own dir name.
    git_common_dir=$(git rev-parse --path-format=absolute --git-common-dir 2> /dev/null)
    local_repo_root=${git_common_dir%/.git}
    local_repo_name=${local_repo_root##*/}

    # No remote means the repo has never been pushed anywhere. Reads local
    # config only, so it never blocks on the network.
    has_remote=false
    if [[ -n "$(git remote 2> /dev/null)" ]]; then
        has_remote=true
    fi

    if [[ -n "$current_branch" ]]; then
        git_branch="$current_branch"

        # Reads local refs only (no fetch), so it never blocks on the network.
        # `@{upstream}` also fails when the configured remote branch is gone
        # (e.g. deleted after a merge + prune), which correctly reads as "not
        # on the remote", so a branch that was never pushed (or whose remote was
        # deleted) gets cyan. Detached HEAD / rebasing have no branch to push, so
        # they stay uncolored.
        has_upstream=false
        if git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' > /dev/null 2>&1; then
            has_upstream=true
        fi

        if [[ "$has_upstream" != "true" ]]; then
            git_branch_color="$cyan"
        fi
    else
        git_dir=$(git rev-parse --git-dir 2> /dev/null)
        rebase_merge_head_file="$git_dir/rebase-merge/head-name"
        rebase_apply_head_file="$git_dir/rebase-apply/head-name"

        if [[ -f "$rebase_merge_head_file" ]]; then
            rebase_branch_ref=$(< "$rebase_merge_head_file")
            git_branch="${rebase_branch_ref#refs/heads/} (rebasing)"
        elif [[ -f "$rebase_apply_head_file" ]]; then
            rebase_branch_ref=$(< "$rebase_apply_head_file")
            git_branch="${rebase_branch_ref#refs/heads/} (rebasing)"
        else
            short_sha=$(git rev-parse --short HEAD 2> /dev/null)
            git_branch="(detached @ ${short_sha:-?})"
        fi
    fi
fi
# Two different "names" exist, and the payload only carries the weaker one:
# `.session_name` is the conversation *title* (custom or AI-generated) and stays
# absent until one is produced. The name the session is actually addressable by
# (`/sessions`, cross-session messaging) lives in the concurrent-sessions
# registry, one small JSON per pid, so prefer that and match it on session id
# rather than on our parent pid, which assumes the harness spawns us directly.
session_registry_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions"
session_id_value=$(echo "$input" | jq -r '.session_id // empty')
session_name=""

if [[ -n "$session_id_value" ]]; then
    session_name=$(jq -r --arg session_id "$session_id_value" 'select(.sessionId == $session_id) | .name // empty' "$session_registry_dir"/*.json 2> /dev/null | head -n 1)
fi

if [[ -z "$session_name" ]]; then
    session_name=$(echo "$input" | jq -r '.session_name // empty')
fi

# Lets the session id open the raw JSONL of this conversation, and the session
# label open the folder beside it.
transcript_path=$(echo "$input" | jq -r '.transcript_path // empty')

# The first UUID segment is enough to recognize the session at a glance without
# spending a full 36 characters of statusline width on it.
session_id_value_short="${session_id_value%%-*}"
session_id="${session_id_value_short:-unknown}"

output_style=$(echo "$input" | jq -r '.output_style.name // empty')

# Depth can also be requested in-conversation ("walk me through why ...") rather
# than by switching the global style.
output_style_display="${output_style:-default}"

# The default style is always shown, so only a deliberately-chosen one gets color;
# otherwise it'd look like something unusual is in effect.
output_style_color=""
if [[ "$output_style_display" != "default" ]]; then
    output_style_color="$cyan"
fi

# The payload omits `vim` entirely when vim mode is off, so a placeholder keeps
# the slot from shifting the rest of the line, the same way the cache, PR and
# rate-limit segments do.
vim_mode=$(echo "$input" | jq -r '.vim.mode // empty')

vim_mode_label=""
vim_mode_color=""

case "$vim_mode" in
NORMAL)
    vim_mode_label="N"
    vim_mode_color="$vim_normal_color"
    ;;
INSERT)
    vim_mode_label="I"
    vim_mode_color="$vim_insert_color"
    ;;
VISUAL)
    vim_mode_label="V"
    vim_mode_color="$vim_visual_color"
    ;;
"VISUAL LINE")
    vim_mode_label="VL"
    vim_mode_color="$vim_visual_color"
    ;;
*)
    # An unknown (future) mode still shows up rather than vanishing.
    vim_mode_label="$vim_mode"
    ;;
esac

has_vim_mode=false
if [[ -n "$vim_mode" ]]; then
    has_vim_mode=true
fi

vim_mode_segment="⌨️${placeholder}"
if [[ "$has_vim_mode" == "true" ]]; then
    vim_mode_segment="⌨️${vim_mode_color}${vim_mode_label}${reset}"
fi

added_dirs_display=""

cost_display=""
if [[ "$SHOW_COST" == "true" ]]; then
    cost_usd=$(echo "$input" | jq -r '.cost.total_cost_usd // ""')

    if [[ -n "$cost_usd" ]]; then
        cost_display=$(printf '$%.2f' "$cost_usd")
    fi
fi

# One field per line so empty values don't collapse the way they would under
# IFS=$'\t' (POSIX "IFS whitespace" rule).
{
    read -r github_repo_host
    read -r github_repo_owner
    read -r github_repo_name
} < <(
    echo "$input" | jq -r '.workspace.repo.host // "", .workspace.repo.owner // "", .workspace.repo.name // ""'
)

five_hour_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_hour_resets=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
seven_day_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
seven_day_resets=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')
spend_limit_pct=$(echo "$input" | jq -r '.rate_limits.spend_limit.used_percentage // empty')
spend_limit_resets=$(echo "$input" | jq -r '.rate_limits.spend_limit.resets_at // empty')

# Build an OSC 8 hyperlink with a unique id. Without an id (or with an id
# shared across spans) some terminals (notably Ghostty) visually group
# adjacent hyperlinks on cmd-hover; the id-scoped close gives each span its
# own scope. BEL terminator (not ESC+\) so a trailing backslash doesn't
# collide with the next color escape's leading backslash on concatenation.
osc8_link() {
    local id=$1
    local url=$2
    local label=$3

    printf '\033]8;id=%s;%s\a%s\033]8;id=%s;\a' "$id" "$url" "$label" "$id"
}

format_reset_short() {
    local target=$1
    local now=$2

    if [[ -z "$target" ]]; then
        echo "${placeholder}"
        return
    fi

    local secs=$((target - now))
    if [[ $secs -le 0 ]]; then
        echo "now"
        return
    fi

    local days=$((secs / 86400))
    local hours=$(((secs % 86400) / 3600))
    local mins=$(((secs % 3600) / 60))

    if [[ $days -gt 0 ]]; then
        echo "${days}${italic}d${reset}${hours}${italic}h${reset}"
    elif [[ $hours -gt 0 ]]; then
        echo "${hours}${italic}h${reset}${mins}${italic}m${reset}"
    else
        echo "${mins}${italic}m${reset}"
    fi
}

now_epoch=$(date +%s)
five_hour_pct_int="${five_hour_pct%.*}"
seven_day_pct_int="${seven_day_pct%.*}"
spend_limit_pct_int="${spend_limit_pct%.*}"
five_hour_reset_display=$(format_reset_short "$five_hour_resets" "$now_epoch")
seven_day_reset_display=$(format_reset_short "$seven_day_resets" "$now_epoch")
spend_limit_reset_display=$(format_reset_short "$spend_limit_resets" "$now_epoch")

# Session-level cache stats come straight from the harness (v2.1.251+), which
# also re-runs this script the moment `expires_at` passes, so the warm→cold
# flip needs no timer of its own.
{
    read -r prompt_cache_present
    read -r prompt_cache_warm
    read -r prompt_cache_expires_at
    read -r prompt_cache_hit_pct
    read -r prompt_cache_ttl
} < <(
    echo "$input" | jq -r '
      (.prompt_cache != null),
      (.prompt_cache.warm // false),
      (.prompt_cache.expires_at // ""),
      ((.prompt_cache.hit_ratio // "") | if . == "" then "" else (. * 100 | floor) end),
      (.prompt_cache.ttl // "")
    '
)

# `review_state` can be absent while `pr` is present.
{
    read -r pr_number
    read -r pr_url
    read -r pr_review_state
} < <(
    echo "$input" | jq -r '
      (.pr.number // ""),
      (.pr.url // ""),
      (.pr.review_state // "")
    '
)

# Same color convention as the rate-limit meters below.
# A sustained drop means the prefix changed (CLAUDE.md edited, tools added, TTL
# lapsed) and the next turns run slower and pricier until the cache rebuilds.
prompt_cache_hit_color() {
    local pct=$1

    if [[ -n "$pct" && $pct -lt 40 ]]; then
        echo "$red"
    elif [[ -n "$pct" && $pct -lt 70 ]]; then
        echo "$yellow"
    fi
}

prompt_cache_segment=""
if [[ "$prompt_cache_present" == "true" ]]; then
    if [[ "$prompt_cache_warm" == "true" ]]; then
        prompt_cache_icon="🔥"
        prompt_cache_state="$(format_reset_short "$prompt_cache_expires_at" "$now_epoch")"

        # The countdown only means something against the lifetime it's racing
        # (5m vs 1h), so show the TTL next to it.
        if [[ -n "$prompt_cache_ttl" ]]; then
            prompt_cache_ttl_value="${prompt_cache_ttl%[a-z]}"
            prompt_cache_ttl_unit="${prompt_cache_ttl#"$prompt_cache_ttl_value"}"
            prompt_cache_state="${prompt_cache_state}/${prompt_cache_ttl_value}${italic}${prompt_cache_ttl_unit}${reset}"
        fi
    else
        prompt_cache_icon="❄️"
        prompt_cache_state=""
    fi

    # A healthy ratio changes nothing you'd do, so the percentage only shows up
    # when it's low enough to be colored, i.e. worth investigating.
    prompt_cache_hit_display=""
    prompt_cache_color=$(prompt_cache_hit_color "$prompt_cache_hit_pct")
    if [[ -n "$prompt_cache_color" ]]; then
        prompt_cache_hit_display="${prompt_cache_color}${bold}${prompt_cache_hit_pct}%${reset}"
    fi

    # A cold cache has no countdown and a healthy or missing ratio has no
    # percentage, so the separator only appears when there are two values to split.
    prompt_cache_separator=""
    if [[ -n "$prompt_cache_hit_display" && -n "$prompt_cache_state" ]]; then
        prompt_cache_separator="$value_separator"
    fi

    prompt_cache_segment="${prompt_cache_icon}${prompt_cache_hit_display}${prompt_cache_separator}${prompt_cache_state}"
else
    # The harness omits `prompt_cache` until the first main-thread response after
    # startup, /clear, resume, fork, or remote attach.
    prompt_cache_segment="🔥${placeholder}"
fi


# Process substitution (`< <(...)`) keeps the loop in the parent shell so the
# accumulated string isn't lost in a subshell.
added_dirs_index=0
while IFS= read -r added_dir; do
    if [[ -z "$added_dir" ]]; then
        continue
    fi

    added_dir_basename=${added_dir##*/}
    added_dir_link=$(osc8_link "statusline-added-${added_dirs_index}" "file://${added_dir}" "📂${added_dir_basename}")
    added_dir_segment="${added_dir_link}"

    if [[ $added_dirs_index -eq 0 ]]; then
        added_dirs_display="${added_dir_segment}"
    else
        added_dirs_display="${added_dirs_display} ${added_dir_segment}"
    fi

    added_dirs_index=$((added_dirs_index + 1))
done < <(echo "$input" | jq -r '.workspace.added_dirs // [] | .[]')

github_repo_display=""
if [[ -n "$github_repo_owner" && -n "$github_repo_name" ]]; then
    github_repo_label="${github_repo_owner}/${github_repo_name}"

    if [[ -n "$github_repo_host" ]]; then
        github_repo_url="https://${github_repo_host}/${github_repo_label}"
        github_repo_display=$(osc8_link "statusline-repo" "$github_repo_url" "${repo_icon}${github_repo_label}")
    else
        github_repo_display="${repo_icon}${github_repo_label}"
    fi
fi

# Only the elevated tiers get a color; a healthy/low percentage stays in the
# default foreground (like the context counter) so colors mean "pay attention".
rate_limit_color() {
    local pct=$1

    if [[ -n "$pct" && $pct -ge 90 ]]; then
        echo "$red"
    elif [[ -n "$pct" && $pct -ge 70 ]]; then
        echo "$yellow"
    fi
}

# Same tiers as the rate-limit meters today, but kept separate so each can be
# tuned on its own: auto-compact only matters near the trigger.
auto_compact_color() {
    local pct=$1

    if [[ -n "$pct" && $pct -ge 90 ]]; then
        echo "$red"
    elif [[ -n "$pct" && $pct -ge 70 ]]; then
        echo "$yellow"
    fi
}

# Green marks the one state that says the PR is ready to land; pending and
# unknown stay in the default foreground.
pr_review_color() {
    local review_state=$1

    case "$review_state" in
    approved) echo "$green" ;;
    changes_requested) echo "${bold}${red}" ;;
    draft) echo "$gray" ;;
    esac
}

# The harness omits rate_limits until the first API response (and entirely on
# API-key billing), and each window can be absent independently. A placeholder
# keeps each meter's slot from vanishing and shifting the rest of the line, the
# same way the cache segment does.
five_hour_segment="⏱️${placeholder}"
if [[ -n "$five_hour_pct_int" ]]; then
    five_hour_color=$(rate_limit_color "$five_hour_pct_int")
    five_hour_emphasis=""
    if [[ -n "$five_hour_color" ]]; then
        five_hour_emphasis="$bold"
    fi

    five_hour_segment="⏱️${five_hour_color}${five_hour_emphasis}${five_hour_pct_int}%${reset}${value_separator}${five_hour_reset_display}"
fi

seven_day_segment="${seven_day_icon}${placeholder}"
if [[ -n "$seven_day_pct_int" ]]; then
    seven_day_color=$(rate_limit_color "$seven_day_pct_int")
    seven_day_emphasis=""
    if [[ -n "$seven_day_color" ]]; then
        seven_day_emphasis="$bold"
    fi

    seven_day_segment="${seven_day_icon}${seven_day_color}${seven_day_emphasis}${seven_day_pct_int}%${reset}${value_separator}${seven_day_reset_display}"
fi

# Unlike the two windows above, the spend limit only exists behind a Claude apps
# gateway (the harness omits it on subscription and API-key setups), so a
# placeholder would be a permanent dead slot there. Render it only when present.
has_spend_limit=false
if [[ -n "$spend_limit_pct_int" ]]; then
    has_spend_limit=true
fi

spend_limit_segment=""
if [[ "$has_spend_limit" == "true" ]]; then
    spend_limit_color=$(rate_limit_color "$spend_limit_pct_int")
    spend_limit_emphasis=""
    if [[ -n "$spend_limit_color" ]]; then
        spend_limit_emphasis="$bold"
    fi

    spend_limit_segment="💳${spend_limit_color}${spend_limit_emphasis}${spend_limit_pct_int}%${reset}${value_separator}${spend_limit_reset_display}"
fi

# The statusline only shows the percentage and reset time; the usage page holds
# the full breakdown. Each meter gets its own link id so a terminal highlights
# them separately instead of as one link spanning the space between them.
usage_settings_url="https://claude.ai/new#settings/usage"

claude_code_docs_url="https://code.claude.com/docs/en"
five_hour_link=$(osc8_link "statusline-five-hour" "$usage_settings_url" "$five_hour_segment")
seven_day_link=$(osc8_link "statusline-seven-day" "$usage_settings_url" "$seven_day_segment")

rate_limits_display="${five_hour_link} ${seven_day_link}"

spend_limit_display=""
if [[ "$has_spend_limit" == "true" ]]; then
    spend_limit_link=$(osc8_link "statusline-spend-limit" "$usage_settings_url" "$spend_limit_segment")
    spend_limit_display=" ${spend_limit_link}"
fi

# 🏠 is pinned to the launch dir so it never moves; a `cd` only prepends the
# dir the session moved into plus the ⏪ alert.
root_dir_display=${root_dir##*/}
root_dir_link=$(osc8_link "statusline-dir" "file://${root_dir}" "🏠${root_dir_display}")
workspace_line="${root_dir_link}"

# Alert prefix so a `cd` away from the launch dir is impossible to miss: it
# changes the meaning of every relative path and the git context.
if [[ "$is_outside_root_dir" == "true" ]]; then
    current_dir_display=${current_dir##*/}
    current_dir_link=$(osc8_link "statusline-current-dir" "file://${current_dir}" "📂${current_dir_display}")
    divergence_link=$(osc8_link "statusline-divergence" "${claude_code_docs_url}/permissions#working-directories" "⏪")
    workspace_line="${current_dir_link} ${divergence_link} ${workspace_line}"
fi

if [[ -n "$added_dirs_display" ]]; then
    workspace_line="${workspace_line} ${added_dirs_display}"
fi

# The repo identity precedes the worktree so the eye reads "which repo, then
# which tree of it" before the branch that tree has checked out.
if [[ "$git_branch_is_repo" != "true" ]]; then
    workspace_line="${workspace_line} ${repo_icon}${placeholder}"
elif [[ -n "$github_repo_display" ]]; then
    workspace_line="${workspace_line} ${github_repo_display}"
else
    # Cyan flags a repo that exists only locally, matching the 🌿 branch's
    # cyan for "not on the remote".
    local_repo_color=""
    is_unpushed_repo=false
    if [[ "$has_remote" != "true" ]]; then
        is_unpushed_repo=true
    fi

    if [[ "$is_unpushed_repo" == "true" ]]; then
        local_repo_color="$cyan"
    fi

    local_repo_label="${repo_icon}${local_repo_color}${local_repo_name}${reset}"
    local_repo_link=$(osc8_link "statusline-repo" "file://${local_repo_root}" "$local_repo_label")
    workspace_line="${workspace_line} ${local_repo_link}"
fi

# A worktree moves the work into a second working directory the user isn't
# looking at, so it gets cyan styling rather than the neutral default of the
# other dir decorations.
is_in_worktree=false
if [[ -n "$worktree_name" ]]; then
    is_in_worktree=true
fi

if [[ "$is_in_worktree" == "true" ]]; then
    worktree_label="${worktree_icon}${cyan}${worktree_name}${reset}"
    worktree_link=$(osc8_link "statusline-worktree" "file://${worktree_path}" "$worktree_label")
    workspace_line="${workspace_line} ${worktree_link}"
else
    workspace_line="${workspace_line} ${worktree_icon}${placeholder}"
fi

if [[ "$git_branch_is_repo" == "true" ]]; then
    branch_label="🌿${git_branch_color}${git_branch}${reset}"

    # Detached HEAD and rebases leave `current_branch` empty, and there is no
    # branch page to open for them. Without repo info there is no host to link to.
    has_branch_url=false
    if [[ -n "$github_repo_url" && -n "$current_branch" ]]; then
        has_branch_url=true
    fi

    if [[ "$has_branch_url" == "true" ]]; then
        # Encode per path segment so `feature/x` keeps its slash but `#`/`?`/`%` can't
        # break the URL.
        branch_path=$(jq -rn --arg branch "$current_branch" '$branch | split("/") | map(@uri) | join("/")')
        branch_label=$(osc8_link "statusline-branch" "${github_repo_url}/tree/${branch_path}" "$branch_label")
    fi

    workspace_line="${workspace_line} ${branch_label}"
fi

# The PR belongs to the branch, so it follows the branch bullet. The harness
# drops `pr` once it merges or closes.
has_pr=false
if [[ -n "$pr_number" ]]; then
    has_pr=true
fi

if [[ "$has_pr" == "true" ]]; then
    pr_color=$(pr_review_color "$pr_review_state")
    pr_link=$(osc8_link "statusline-pr" "$pr_url" "${pr_icon}#${pr_number}")
    workspace_line="${workspace_line} ${pr_color}${pr_link}${reset}"
else
    workspace_line="${workspace_line} ${pr_icon}${placeholder}"
fi

# The `--advisor` flag isn't in the payload, so read it from the launching
# `claude` process. The statusline may run under a shell wrapper, so walk up a
# few ancestors instead of trusting `$PPID`; the cap keeps a missing match from
# scanning the whole tree on every render.
read_advisor_flag() {
    local retval=""
    local pid=$PPID
    local depth args

    for depth in 1 2 3 4; do
        args=$(ps -o args= -p "$pid" 2> /dev/null)
        # Match the executable alone: shell wrappers mention `claude` paths
        # in their arguments and would otherwise match first.
        local executable="${args%% *}"
        local is_claude_process=false
        if [[ "${executable##*/}" == "claude" ]]; then
            is_claude_process=true
        fi

        if [[ "$is_claude_process" == "true" ]]; then
            retval=$(printf '%s' "$args" | sed -nE 's/.*--advisor[= ]([^ ]+).*/\1/p')
            break
        fi

        pid=$(ps -o ppid= -p "$pid" 2> /dev/null | tr -d ' ')
        local is_tree_exhausted=false
        if [[ -z "$pid" || "$pid" -le 1 ]]; then
            is_tree_exhausted=true
        fi

        if [[ "$is_tree_exhausted" == "true" ]]; then
            break
        fi
    done

    printf '%s' "$retval"
}

# The flag wins over the setting `/advisor` persists, mirroring CLI precedence.
# A mid-session `/advisor` change, remote sessions, and the account-level
# availability gate still aren't visible from here, so this is the configured
# advisor rather than a guarantee it's consulted.
advisor_model=$(read_advisor_flag)
advisor_model="${advisor_model:-$(read_merged_setting advisorModel)}"

advisor_docs_url="${claude_code_docs_url}/advisor"
has_advisor=false
if [[ -n "$advisor_model" ]]; then
    has_advisor=true
fi

advisor_segment="🤝🏻${placeholder}"
if [[ "$has_advisor" == "true" ]]; then
    advisor_initial=$(printf '%s' "${advisor_model:0:1}" | tr '[:lower:]' '[:upper:]')
    advisor_segment="🤝🏻${advisor_initial}${advisor_model:1}"
fi

advisor_link=$(osc8_link "statusline-advisor" "$advisor_docs_url" "$advisor_segment")

# Uncolored on purpose: the auto-compact percentage beside it carries the warning.
context_segment="🪣${context_pct}%/${context_display}"
context_link=$(osc8_link "statusline-context" "${claude_code_docs_url}/context-window" "$context_segment")

# Keeps the token count when auto-compact is off, since no other segment shows it.
auto_compact_segment="🗜️${placeholder}${value_separator}${tokens_k}${italic}k${reset}"
if ! is_auto_compact_disabled; then
    auto_compact_pct_color=$(auto_compact_color "$auto_compact_progress_pct")
    auto_compact_emphasis=""
    if [[ -n "$auto_compact_pct_color" ]]; then
        auto_compact_emphasis="$bold"
    fi

    # The denominator is the trigger point, not the window, so the percentage
    # beside it reads as a plain fraction of it.
    auto_compact_trigger_display="$placeholder"
    if [[ -n "$auto_compact_window" ]]; then
        auto_compact_trigger_k=$((auto_compact_trigger_tokens / 1000))
        auto_compact_trigger_display="${auto_compact_trigger_k}${italic}k${reset}"
    fi

    auto_compact_segment="🗜️${auto_compact_pct_color}${auto_compact_emphasis}${auto_compact_progress_pct}%${reset}/${auto_compact_trigger_display}"
fi

# Nothing is measured before the first response or right after a compaction, so
# zeros would only be noise.
if [[ $total_input_tokens -eq 0 ]]; then
    auto_compact_segment="🗜️${placeholder}"
fi

auto_compact_link=$(osc8_link "statusline-auto-compact" "${claude_code_docs_url}/model-config#context-window-and-auto-compaction" "$auto_compact_segment")

# Opus 5.5 is the expected model, so only a different one gets color and stands out.
model_color=""
if [[ "$model" != "Opus 5.5" ]]; then
    model_color="$cyan"
fi

model_label="🧙🏻‍♂️${model_color}${model}${reset}"
model_link=$(osc8_link "statusline-model" "${claude_code_docs_url}/model-config" "$model_label")

# Shows ➖ when unset because there is no single value to show: subagents on the
# session model's family inherit the session effort already shown, while other
# families (e.g. forked skills on haiku/sonnet) use their own saved or default
# level. When set, the env var outranks both, but not an explicit `effort:`.
# `inherit` is a valid env var value that opts back into that same behavior.
subagent_effort_marker="➖"
if [[ -n "$subagent_effort_level" && "$subagent_effort_level" != "inherit" ]]; then
    subagent_effort_marker=$(format_effort_level "$subagent_effort_level")
fi

effort_link=$(osc8_link "statusline-effort" "${claude_code_docs_url}/model-config#adjust-effort-level" "💪🏻${effort_display}")
# Separate link and id: the session effort docs don't cover subagent effort.
subagent_effort_link=$(osc8_link "statusline-subagent-effort" "${claude_code_docs_url}/sub-agents#choose-an-effort-level" "👷🏻‍♂️${subagent_effort_marker}")

fast_mode_segment=""
if [[ "$SHOW_FAST_MODE" == "true" ]]; then
    fast_mode_link=$(osc8_link "statusline-fast-mode" "${claude_code_docs_url}/fast-mode" "🏃🏻💵${fast_mode_display}")

    # The leading space lives here so a hidden fast mode doesn't leave a double space.
    fast_mode_segment=" ${fast_mode_link}"
fi

focus_mode_link=$(osc8_link "statusline-focus" "${claude_code_docs_url}/fullscreen#search-and-review-the-conversation" "$focus_mode_segment")
vim_mode_link=$(osc8_link "statusline-vim-mode" "${claude_code_docs_url}/interactive-mode#vim-editor-mode" "$vim_mode_segment")

# `${var^}` needs bash 4 and /bin/bash on macOS is 3.2, hence `tr` on the first char.
output_style_initial=$(printf '%s' "${output_style_display:0:1}" | tr '[:lower:]' '[:upper:]')
output_style_title="${output_style_initial}${output_style_display:1}"

# Names arrive capitalized for built-ins ("Concise") and lowercase for `default`,
# so match case-insensitively. The match picks the docs section that explains the
# style; custom styles have no section of their own, so they land on how to write one.
output_style_key=$(printf '%s' "$output_style_display" | tr '[:upper:]' '[:lower:]')

case "$output_style_key" in
proactive)
    output_style_anchor="proactive"
    ;;
concise)
    output_style_anchor="concise"
    ;;
explanatory)
    output_style_anchor="explanatory"
    ;;
learning)
    output_style_anchor="learning"
    ;;
default)
    output_style_anchor="default"
    ;;
*)
    output_style_anchor="create-a-custom-output-style"
    ;;
esac

output_style_label="💅🏻${output_style_color}${output_style_title}${reset}"
output_style_url="${claude_code_docs_url}/output-styles#${output_style_anchor}"
output_style_link=$(osc8_link "statusline-output-style" "$output_style_url" "$output_style_label")

# Trails the rate-limit meters so the quota figures read first; the cache only
# explains how cheaply those turns ran.
prompt_cache_display=""
if [[ -n "$prompt_cache_segment" ]]; then
    prompt_cache_link=$(osc8_link "statusline-prompt-cache" "${claude_code_docs_url}/prompt-caching#check-cache-performance" "$prompt_cache_segment")
    prompt_cache_display=" ${prompt_cache_link}"
fi

state_line="${model_link} ${advisor_link} ${effort_link} ${subagent_effort_link}${fast_mode_segment} ${focus_mode_link} ${output_style_link}"

# Split from the state line so settings the user picks sit apart from what the
# session has consumed; the usage figures change every turn, the settings rarely.
usage_line="${auto_compact_link} ${context_link} ${rate_limits_display}${prompt_cache_display}${spend_limit_display}"

if [[ -n "$cost_display" ]]; then
    cost_link=$(osc8_link "statusline-cost" "${claude_code_docs_url}/costs" "$cost_display")
    usage_line="${usage_line} ${gray}${cost_link}${reset}"
fi

session_id_segment="${session_id_icon}${session_id}"

has_transcript_path=false
if [[ -n "$transcript_path" ]]; then
    has_transcript_path=true
fi

if [[ "$has_transcript_path" == "true" ]]; then
    session_id_segment=$(osc8_link "statusline-session-id" "file://${transcript_path}" "$session_id_segment")
fi

usage_line="${usage_line} ${session_id_segment}"

# Trails the state line: it identifies the session rather than describing a
# setting, so it sits past the settings the user picks.
session_label="${session_icon}${placeholder}"

has_session_name=false
if [[ -n "$session_name" ]]; then
    has_session_name=true
fi

if [[ "$has_session_name" == "true" ]]; then
    session_label="${session_icon}${session_name}"

    # The session id already opens the transcript, so the label opens the
    # folder beside it (subagent transcripts, persisted tool results) instead.
    # The harness only creates that folder once a subagent runs or a tool
    # result is persisted, so skip the link rather than point at nothing.
    session_dir="${transcript_path%.jsonl}"
    has_session_dir=false
    if [[ -n "$transcript_path" && -d "$session_dir" ]]; then
        has_session_dir=true
    fi

    if [[ "$has_session_dir" == "true" ]]; then
        session_label=$(osc8_link "statusline-session" "file://${session_dir}/" "${session_icon}${session_name}")
    fi
fi

state_line="${state_line} ${session_label}"

# Prepended here because the link is built after the workspace line; the mode
# leads so it sits at a fixed position regardless of how long the dir names are.
if [[ "$SHOW_VIM_MODE" == "true" ]]; then
    workspace_line="${vim_mode_link} ${workspace_line}"
fi

echo -e "$workspace_line"
echo -e "$state_line"
echo -e "$usage_line"

