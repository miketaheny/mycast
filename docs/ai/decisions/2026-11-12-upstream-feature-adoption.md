# Upstream reliability and feature adoption

Status: Accepted for this implementation, November 12, 2026.

The user authorized the reliability fixes and all five additions from the upstream review. The
review compared upstream `ede02bf3` with the fork at `9b9ee17f` plus its uncommitted work. Port
selected changes into that working tree, preserving the My Launcher identity, capture-feature
retirement, Apple Automatic/PCC routing and newly added display-profile memory.

## Sources and scope

- [Audit safeguards, #1772](https://github.com/abue-ammar/tinycast/pull/1772): clipboard capture
  generations and transactional quicklink import/replacement.
- [Fullscreen display moves, #1785](https://github.com/abue-ammar/tinycast/pull/1785): fullscreen
  transitions, display wrapping and proportional/fixed-size movement.
- [Calculator, #1771](https://github.com/abue-ammar/tinycast/pull/1771),
  [#1823](https://github.com/abue-ammar/tinycast/pull/1823) and
  [#1831](https://github.com/abue-ammar/tinycast/pull/1831): the expanded pure parser and regression
  corpus. Keep existing network services and generated data rather than importing a new rate proxy.
- [Chat presets, #1796](https://github.com/abue-ammar/tinycast/pull/1796): library, composer selection,
  saved-session stamps and tool scopes.
- [Snippet controls, #1881](https://github.com/abue-ammar/tinycast/pull/1881): pinning, copy and browser
  default action. Keep existing test filenames and form geometry rather than importing unrelated
  renames or global radius changes.
- [Responses tool calls, #1773](https://github.com/abue-ammar/tinycast/pull/1773),
  [API reasoning, #1830](https://github.com/abue-ammar/tinycast/pull/1830) and
  [search/accessibility, #1883](https://github.com/abue-ammar/tinycast/pull/1883): provider wire formats,
  reasoning choices, hosted search/citations and the attached-file accessibility fix.

## Local adaptations

Fullscreen transitions own cancellation and acquire the automatic-placement pause lease. A newer
command, closing window, terminating process, disabled feature or shutdown cancels outstanding work.
Restoration/learning resumes only through the placement coordinator's configuration checks.

`ChatPresetStore` belongs in Service and receives its channel-local directory from AppCore. Preset
creation time is supplied by the editor. Questions use the existing DialogController. Preset
instructions never enter any Apple route, including Automatic or PCC; inherited preset models that
resolve to Apple are refused at selection. Existing PCC verification and per-reply consent checks
remain authoritative. Opaque Responses items are rejected by Apple routing and remain transient
inside API tool rounds rather than saved chat history.

Provider output metadata is a ceiling, not permission to raise a caller's requested token budget.
The Anthropic request uses the lower of the two, preserving smaller generation requests from other
features. Model reasoning levels remain declared/discovered per connection, without changing users'
saved model selections. Credentials remain in Keychain and network sessions remain cacheless and
ephemeral.

Request formats were checked against official
[OpenAI web search](https://developers.openai.com/api/docs/guides/tools-web-search),
[OpenAI reasoning](https://developers.openai.com/api/docs/guides/reasoning),
[Anthropic search](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool),
[Anthropic effort](https://platform.claude.com/docs/en/build-with-claude/effort) and
[Gemini compatibility](https://ai.google.dev/gemini-api/docs/openai) documentation. Validation uses
local fixtures; no paid provider generation is needed for the implementation checks.

The required checks also retire CompactFavoritesMigration under the existing one-stable-release
rule (contained in v0.12.8), and compare compiled camera privacy translations with the current
catalog instead of hardcoding the old product name. RetiredCaptureFeaturesMigration is preserved.

Feature contracts and acceptance checks remain in the existing AI, calculator, snippets, clipboard,
quicklinks and window-management documents, with executed validation recorded in testing.md.
