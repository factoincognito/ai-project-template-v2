# shellcheck shell=bash
# Sourced by the scripts of tools/pr/ that judge or merge a PR (PO-242,
# library/designs/central-tool-set/design.md 3.2): the settings of a project.
#
# load_settings SCRIPT OWNER/REPO [FILE] reads the entry of the repository from FILE, by default
# the projects.json beside this file, into $settings (JSON), and ends the script with exit 2 when
# there is no entry, a key is unknown or missing, or a value has another form than here:
#   default_branch   the branch PRs are merged into
#   required_checks  the check runs that must be there and green; [] means that a PR without any
#                    check run passes, while a run that is there must still be green
#   may_skip         the check runs that may end as skipped; any other skipped run refuses
#   ignore_checks    the check runs that do not count
#   ci_verdict       null. No CI verdict counts in place of Crog's; vizi's CI reviewer: PO-242
#   ungated_paths    patterns of the files that need no review (RULES.md § 28 (1) (c))
#   code_paths, not_code_paths   patterns of the files that make a PR a code PR, and the
#                    exceptions among them
#   changelog        none; named: CHANGELOG.md names each merged PR (#N); by_day: it links each
#                    (/pull/N) under "### Merged pull requests, <UTC day of the merge>"
#   records          sets of status, backlog and done (each a path or null) and prefixes, the
#                    starts of the IDs of the entries in them
#   exempt           names of exemptions; the one there is: rules-edition, the PRs that bring a
#                    Rules edition into the template
# In a pattern `*` stands for any text, `/` included, and `?` for one character.
#
# setting KEY prints a list, one item on a line, or a single value; settings_regex KEY prints the
# patterns of a list as one regular expression for jq, which matches nothing for an empty list.

load_settings() {
  local problem file=${3:-$(dirname "${BASH_SOURCE[0]}")/projects.json}
  # shellcheck disable=SC2016 # a jq program
  problem=$(jq -n -r --arg repo "$2" '
    def texts: type == "array" and all(.[]; type == "string" and length > 0);
    def path: . == null or (type == "string" and length > 0);
    def record_set: type == "object" and keys == ["backlog", "done", "prefixes", "status"]
      and (.backlog | path) and (.done | path) and (.status | path)
      and (.prefixes | texts and length > 0 and all(.[]; test("^[A-Z][A-Z0-9]*$")));
    def right($key):
      if $key == "default_branch" then type == "string" and length > 0
      elif $key == "ci_verdict" then . == null
      elif $key == "changelog" then IN("none", "named", "by_day")
      elif $key == "records" then type == "array" and all(.[]; record_set)
      elif $key == "exempt" then texts and all(.[]; . == "rules-edition")
      else texts end;
    ["default_branch", "required_checks", "may_skip", "ignore_checks", "ci_verdict", "ungated_paths",
     "code_paths", "not_code_paths", "changelog", "records", "exempt"] as $known
    | [inputs] as $values
    | if ($values | length) != 1 then "the file does not hold one JSON value but \($values | length)" else $values[0]
    | if type != "object" then "the file is no JSON object"
      elif has($repo) | not then "\($repo) has no entry: it is not under the central tool set"
      elif .[$repo] | type != "object" then "the entry of \($repo) is no JSON object"
      else .[$repo] as $entry
        | [($entry | keys - $known | .[] | "unknown key \(.)"),
           ($known - ($entry | keys) | .[] | "missing key \(.)"),
           ($known[] | select(. as $key | ($entry | has($key)) and ($entry[$key] | right($key) | not)) | "wrong value of \(.)")]
        | if length == 0 then empty else "the entry of \($repo): \(join(", "))" end
      end end' "$file" 2>&1) || problem="cannot read it: $problem"
  if [ -n "$problem" ]; then
    echo "$1: settings in $file: $problem" >&2
    exit 2
  fi
  settings=$(jq -c --arg repo "$2" '.[$repo]' "$file")
}

setting() { jq -r --arg key "$1" '.[$key] | if type == "array" then .[] else . end' <<< "$settings"; }

settings_regex() {
  # shellcheck disable=SC2016 # a jq program
  jq -r --arg key "$1" '.[$key]
    | map(gsub("(?<c>[.+^$(){}|\\[\\]\\\\])"; "\\" + .c) | gsub("[*]"; ".*") | gsub("[?]"; "."))
    | if length == 0 then "(?!)" else "^(" + join("|") + ")$" end' <<< "$settings"
}
