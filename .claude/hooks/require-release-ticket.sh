#!/bin/bash
# PreToolUse hook on Write/Edit/MultiEdit: when the target path looks like a
# mobile release / store submission file, enforce the release-ticket-first rule.
#
# Enforces `.claude/rules/workflow-gates.md` gate 3b (mobile release) —
# "any edit to release paths requires a labelled release ticket + linked
# release AgDR". Backs up the `/release-train` skill: skill creates the
# ticket + AgDR; this hook refuses to let writes happen without them.
#
# Three gates in order:
#
#   G1. Active ticket marker exists (same resolution as
#       require-active-ticket.sh — per-project first, then fallback).
#   G2. The referenced tracker issue is OPEN and carries the release
#       label (default "release", overridable per project).
#   G3. The issue body references an AgDR at
#       `docs/agdr/AgDR-\d+-.*app-store.*\.md`.
#
# If any gate fails, block with a message pointing at `/release-train`.
#
# Pass-through (exit 0) paths:
#   - FILE_PATH doesn't match any release-path pattern
#   - FILE_PATH is under .claude/, docs/, projects/*/docs/, any *.md
#   - Any *.example file
#
# Path patterns are overridable per project via
# `.claude/project-config.json`:
#
#   {
#     "release_paths": ["fastlane/**", "distribution/**"],
#     "release_label": "app-store"
#   }
#
# The config is read from `<ops_root>/.claude/project-config.json` if
# present, otherwise defaults below apply.

INPUT=$(cat)
TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // empty' 2>/dev/null)
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // .tool_input.path // empty' 2>/dev/null)

# Bash-tool path: if the command writes, try to extract the target so we
# can apply the release-path matcher to it. Falls back to command-string
# matching for CI/deploy commands.
if [ "$TOOL_NAME" = "Bash" ]; then
  COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)
  [ -z "$COMMAND" ] && exit 0

  HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"

  # Check if the bash command itself is a release-related operation
  # even before checking for file writes.
  case "$COMMAND" in
    *fastlane\ deliver*|*fastlane\ supply*|*fastlane\ upload*|\
    *eas\ submit*|*codepush\ release*|*appcenter\ distribute*|\
    *xcodebuild\ -exportArchive*|*xcrun\ altool*|\
    *gradlew\ publish*|*gradlew\ bundleRelease*)
      # This is a release/deploy command — proceed to gate checks.
      # Set FILE_PATH to a sentinel so the gate logic runs.
      FILE_PATH="__release_command__"
      ;;
  esac

  # Also check for file writes to release config paths.
  if [ "$FILE_PATH" != "__release_command__" ]; then
    if [ -f "$HOOK_DIR/_lib-detect-bash-write.sh" ]; then
      # shellcheck source=/dev/null
      . "$HOOK_DIR/_lib-detect-bash-write.sh"
      if ! bash_command_appears_to_write "$COMMAND"; then
        exit 0
      fi
      FILE_PATH=$(bash_extract_write_target "$COMMAND")
    else
      exit 0
    fi
  fi
fi

if [ -z "$FILE_PATH" ]; then
  exit 0
fi

# --------- Exempt meta / docs / example files ---------
case "$FILE_PATH" in
  */.claude/*|*/.claude|*/docs/*|*/docs) exit 0 ;;
  *.md|*.example) exit 0 ;;
esac

# --------- Discover ops root ---------
HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null)
OPS_ROOT=""
if [ -n "$REPO_ROOT" ]; then
  if [ -f "$HOOK_DIR/_lib-ops-root.sh" ]; then
    # shellcheck source=/dev/null
    . "$HOOK_DIR/_lib-ops-root.sh"
    OPS_ROOT=$(resolve_ops_root "$REPO_ROOT")
  else
    r="$REPO_ROOT"
    while [ -n "$r" ] && [ "$r" != "/" ]; do
      if [ -f "$r/.apexyard-fork" ]; then
        OPS_ROOT="$r"
        break
      fi
      if [ -f "$r/onboarding.yaml" ] && [ -f "$r/apexyard.projects.yaml" ]; then
        OPS_ROOT="$r"
        break
      fi
      r=$(dirname "$r")
    done
  fi
fi
MARKER_HOME="${OPS_ROOT:-$REPO_ROOT}"
MARKER_HOME="${MARKER_HOME:-.}"

# Resolve the workspace dir (defaults to $OPS_ROOT/workspace; v2
# split-portfolio adopters point at the private sibling repo).
WORKSPACE_DIR="$OPS_ROOT/workspace"
if [ -n "$OPS_ROOT" ] && [ -f "$HOOK_DIR/_lib-portfolio-paths.sh" ] && [ -f "$HOOK_DIR/_lib-read-config.sh" ]; then
  # shellcheck source=/dev/null
  . "$HOOK_DIR/_lib-read-config.sh"
  # shellcheck source=/dev/null
  . "$HOOK_DIR/_lib-portfolio-paths.sh"
  resolved_ws=$(portfolio_workspace_dir 2>/dev/null)
  if [ -n "$resolved_ws" ]; then
    WORKSPACE_DIR="$resolved_ws"
  fi
fi

# --------- Load project-config overrides ---------
RELEASE_LABEL="release"
CUSTOM_PATHS=""
PCONFIG="$MARKER_HOME/.claude/project-config.json"
if [ -f "$PCONFIG" ] && command -v jq >/dev/null 2>&1; then
  label=$(jq -r '.release_label // empty' "$PCONFIG" 2>/dev/null)
  [ -n "$label" ] && RELEASE_LABEL="$label"
  CUSTOM_PATHS=$(jq -r '.release_paths // [] | join("\n")' "$PCONFIG" 2>/dev/null)
fi

# --------- Does this path look like a release artifact? ---------
is_release_path() {
  local path="$1"

  # Sentinel from bash command detection (fastlane deliver, eas submit, etc.)
  if [ "$path" = "__release_command__" ]; then
    return 0
  fi

  # Project-configured patterns take precedence if any
  if [ -n "$CUSTOM_PATHS" ]; then
    while IFS= read -r pat; do
      [ -z "$pat" ] && continue
      # shellcheck disable=SC2254
      case "$path" in
        $pat) return 0 ;;
      esac
    done <<< "$CUSTOM_PATHS"
    return 1
  fi

  # Default patterns.
  case "$path" in
    # Fastlane configuration files
    */fastlane/Fastfile|*/Fastfile) return 0 ;;
    */fastlane/Appfile|*/Appfile) return 0 ;;
    */fastlane/Matchfile|*/Matchfile) return 0 ;;
    */fastlane/Deliverfile|*/Deliverfile) return 0 ;;
    */fastlane/Snapfile|*/Snapfile) return 0 ;;
    # Release-variant service configuration files
    # (these typically contain API keys or app IDs that differ per environment)
    */GoogleService-Info.plist) return 0 ;;
    */google-services.json) return 0 ;;
    # Expo EAS configuration
    */eas.json) return 0 ;;
    # Gradle publish/bundle release config
    */publish.gradle|*/publishing.gradle) return 0 ;;
    # App Store metadata / Play Store listing files
    */metadata/**) return 0 ;;
    */fastlane/metadata/*) return 0 ;;
  esac
  return 1
}

if ! is_release_path "$FILE_PATH"; then
  exit 0
fi

# --------- Gate 1: active ticket marker ---------
PROJECT=""
if [ -n "$WORKSPACE_DIR" ]; then
  case "$FILE_PATH" in
    "$WORKSPACE_DIR"/*)
      tail="${FILE_PATH#$WORKSPACE_DIR/}"
      PROJECT="${tail%%/*}"
      ;;
  esac
fi
if [ -z "$PROJECT" ] && [ -n "$OPS_ROOT" ]; then
  case "$FILE_PATH" in
    "$OPS_ROOT"/workspace/*)
      tail="${FILE_PATH#$OPS_ROOT/workspace/}"
      PROJECT="${tail%%/*}"
      ;;
  esac
fi

MARKER=""
if [ -n "$PROJECT" ] && [ -f "$MARKER_HOME/.claude/session/tickets/$PROJECT" ]; then
  MARKER="$MARKER_HOME/.claude/session/tickets/$PROJECT"
elif [ -f "$MARKER_HOME/.claude/session/current-ticket" ]; then
  MARKER="$MARKER_HOME/.claude/session/current-ticket"
fi

if [ -z "$MARKER" ]; then
  cat >&2 <<MSG
BLOCKED: No active ticket set — and this file looks like a mobile release
configuration.

Mobile releases need a dedicated labelled ticket + release AgDR, because
native app releases are IRREVERSIBLE once published to the store.

Run /release-train to create both in one guided flow:

  /release-train${PROJECT:+ $PROJECT}

Then /start-ticket <owner/repo>#<number> to activate the new ticket for
this session, and retry the edit.

Path matched release pattern: $FILE_PATH
MSG
  exit 2
fi

# --------- Parse marker for repo + issue number ---------
TICKET_REPO=$(grep -E '^repo=' "$MARKER" | head -1 | cut -d= -f2-)
TICKET_NUM=$(grep -E '^number=' "$MARKER" | head -1 | cut -d= -f2-)

if [ -z "$TICKET_REPO" ] || [ -z "$TICKET_NUM" ]; then
  cat >&2 <<MSG
BLOCKED: Active ticket marker at $MARKER is missing \`repo=\` or
\`number=\` — can't verify release discipline without those fields.

Re-run /start-ticket to rewrite the marker cleanly, or /release-train to
create a fresh release ticket.
MSG
  exit 2
fi

# --------- Gate 2: issue is open + has release label ---------
ISSUE_JSON=$(gh issue view "$TICKET_NUM" --repo "$TICKET_REPO" --json state,labels,body 2>/dev/null)
if [ -z "$ISSUE_JSON" ]; then
  cat >&2 <<MSG
BLOCKED: Could not fetch ${TICKET_REPO}#${TICKET_NUM} from GitHub.
Network / auth problem? Or the issue doesn't exist?

Release files can't be edited without a verifiable release ticket.
Check your gh auth status, or run /release-train to create a new ticket.
MSG
  exit 2
fi

STATE=$(echo "$ISSUE_JSON" | jq -r .state)
HAS_LABEL=$(echo "$ISSUE_JSON" | jq -r --arg L "$RELEASE_LABEL" '.labels | map(.name) | index($L) != null')
BODY=$(echo "$ISSUE_JSON" | jq -r .body)

if [ "$STATE" != "OPEN" ]; then
  cat >&2 <<MSG
BLOCKED: Active ticket ${TICKET_REPO}#${TICKET_NUM} is $STATE, not OPEN.
Release files require an OPEN labelled ticket. Run /release-train to create
a fresh one, or /start-ticket on a different OPEN release ticket.
MSG
  exit 2
fi

if [ "$HAS_LABEL" != "true" ]; then
  cat >&2 <<MSG
BLOCKED: Active ticket ${TICKET_REPO}#${TICKET_NUM} does not have the
\`$RELEASE_LABEL\` label.

Mobile releases need a dedicated labelled ticket — the label is the signal
that a reviewer should scrutinise rollback mitigation, phased rollout plan,
and monitoring before approval.

Two options:
  1. Add the label to the existing ticket if it genuinely is a release:
       gh issue edit $TICKET_NUM --repo $TICKET_REPO --add-label "$RELEASE_LABEL"
     Then edit the body to include the release-shape fields and link an
     AgDR (see /release-train output for the body template).
  2. Create a fresh release ticket + AgDR:
       /release-train${PROJECT:+ $PROJECT}
     Then /start-ticket the new ticket and retry.
MSG
  exit 2
fi

# --------- Gate 3: body references a release AgDR ---------
if ! echo "$BODY" | grep -qE 'docs/agdr/AgDR-[0-9]+-[^[:space:]]*app-store[^[:space:]]*\.md'; then
  cat >&2 <<MSG
BLOCKED: Active ticket ${TICKET_REPO}#${TICKET_NUM} has the
\`$RELEASE_LABEL\` label but its body does not reference a release
AgDR matching \`docs/agdr/AgDR-\\d+-.*app-store.*\\.md\`.

A release-class change needs a paired Agent Decision Record capturing
rollback mitigation, phased rollout, monitoring plan, and go/no-go criteria.

Create one with /release-train, or if the AgDR already exists, edit the
ticket body to include a reference to it:

  gh issue edit $TICKET_NUM --repo $TICKET_REPO --body-file <path>

The regex the hook checks is permissive — any occurrence of the AgDR
relative path in the body satisfies gate 3.
MSG
  exit 2
fi

# All gates passed — allow the edit.
exit 0
