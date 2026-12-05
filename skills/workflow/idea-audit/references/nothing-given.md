# idea-audit: pre-flight check 3, nothing given

Read only when the request came with no text, file or URL. When it came with one, skip this file
and add no line about what you used.

Use content already in this conversation that fits (the last message, a pasted thread, a file
or URL named earlier) and say in one line what you used. Else, when a page open in Orca's browser
in the current workspace fits, read it through the `orca-cli` skill (`orca tab list` without
`--worktree all`) and say in one line which page you used; when there is no Orca, no open page
there, or the page does not fit, skip this step without mentioning Orca, the browser or the
skipped steps. Else the whole reply is one line that asks for a link, a file or the text, and
nothing else.
