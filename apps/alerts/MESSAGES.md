# Telegram messages

Every message goes through `notify-telegram`, which sends it as a Telegram [rich message](https://core.telegram.org/bots/api#rich-message-formatting-options).

| Command | Use it for |
|---|---|
| `notify-telegram "TITLE" < text` | Anything written for a person. The text is Markdown |
| `notify-telegram --html "TITLE" < html` | Scripts that build a table from data. Escape the values |
| `notify-telegram --log "TITLE" < text` | Raw output of a failed command. Shown as code |

## Style

1. **Title:** an emoji and the subject, such as `🐳 Container updates`. Use ⚠️ if something is wrong. It becomes the heading, so don't repeat it.
2. **First line:** the result in one sentence, such as "3 updated, 1 blocked".
3. **A table** for two or more things with the same details. At most 4 columns, because it is read on a phone. The name comes first, with its state (✅ updated or fine, ⏸️ waiting, ❌ failed), and **Notes** comes last.
4. **Short cells:** a few words. A longer explanation goes below the table. Leave a note empty if there is nothing to say.
5. **What I need to do** goes last, under `#### 👉 For you`, as a checklist (`- [ ]`). Leave the section out if there is nothing.
6. Names of files, settings and commands in `code`. Links as `[text](url)`: plain addresses are not clickable.
7. Long details that are rarely needed go in `<details><summary>Title</summary>`, an empty line, the text, an empty line, `</details>`.

Never include secrets or private addresses.
