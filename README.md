# Expander Plus

A macOS menu bar text expander for Apple Silicon. Type a trigger and it is replaced with a snippet; press a hotkey to search snippets and prompt files and insert one at the cursor.

It is a personal project: built from source, self-signed, not notarised and not distributed as a binary.

## Features

- **Trigger expansion:** snippets defined in YAML files, in the same match format Espanso uses. Supports a caret marker (`$|$`) and `date`, `shell`, `clipboard`, `echo` and `random` variables.
- **Search bar:** a floating panel on a global hotkey, listing snippets and prompts. Enter inserts the selection at the cursor of the app you were in.
- **Prompt files:** every Markdown file in the configured prompt folders is searchable by name and content, with no per-file setup.
- **Preview:** Tab shows the full text of the selected item. Prompts are rendered as Markdown; snippets are shown as they will be inserted.
- **Per-app timing:** insertion delays can be tuned for individual apps, which matters for Electron editors such as VS Code.
- **Live reload:** config and prompt folders are watched; changes apply on save.

## Requirements

- An Apple Silicon Mac running macOS 14 or later.
- Xcode with a Swift 6 toolchain.

## Build and install

```sh
./scripts/build-app.sh
open ~/Applications/ExpanderPlus.app
```

The script builds a release binary, wraps it in an app bundle, signs it and installs it to `~/Applications/ExpanderPlus.app`.

**Signing.** macOS ties the Accessibility permission to an app's code signature, so an unsigned build would lose the permission on every rebuild. On first run the script creates a self-signed code-signing certificate in a dedicated keychain (`~/Library/Keychains/expander-plus-signing.keychain-db`) and adds that keychain to your search list. The keychain's password is in the script in plain text; it protects nothing but that certificate.

**Permission.** On first launch, grant Accessibility under System Settings → Privacy & Security → Accessibility. The app needs it to observe typed keys and to send the keystrokes that perform an expansion.

**Login item.** Use "Launch at Login" in the menu bar item's menu.

## How expansion works

```mermaid
sequenceDiagram
    participant U as You
    participant T as Event tap
    participant I as Injector
    participant A as Front app
    U->>T: type the trigger
    T->>I: trigger matched, final key swallowed
    I->>T: hold further keystrokes
    I->>A: backspaces to delete the trigger
    I->>I: save clipboard, stage the snippet
    I->>A: Cmd+V
    I->>A: left arrows to the caret marker
    I->>T: replay held keystrokes
    I->>I: restore clipboard
```

Text is always inserted by pasting. The staged clipboard entry is marked transient so clipboard managers ignore it, and the previous clipboard is restored afterwards. In browsers, an inline autocomplete suggestion is detected through the Accessibility API so the trigger is still deleted cleanly.

Expansion is unavailable while macOS secure input is active, for example in password fields.

## Configuration

The config folder defaults to `~/.config/expander-plus`. Choose another from the menu (Change Config Folder…) or from a terminal:

```sh
~/Applications/ExpanderPlus.app/Contents/MacOS/ExpanderPlus --set-config ~/path/to/folder
```

```
<config folder>/
  expander-plus.yml   settings (optional)
  match/              snippet files (.yml / .yaml, any depth)
  prompts/            prompt files (.md / .txt, any depth)
```

Problems found while loading are listed in the menu under "Config Issues".

### Settings: `expander-plus.yml`

Every field is optional.

| Field | Default | Meaning |
|---|---|---|
| `search_shortcut` | `ALT+SHIFT+SPACE` | Global hotkey for the search bar. Modifiers (`CMD`, `ALT`, `CTRL`, `SHIFT`) and a key joined with `+`. |
| `preview_theme` | `light` | Colours of the preview: `light`, `dark` or `system`. The rest of the search bar follows macOS. |
| `prompt_folders` | `[prompts]` | Folders scanned for prompt files. `~` is expanded; relative paths start at the config folder. |
| `key_delay_ms` | `10` | Gap between synthetic key presses. |
| `backspace_settle_ms` | `40` | Wait after deleting the trigger, before pasting. |
| `per_backspace_ms` | `5` | Added to `backspace_settle_ms` once per backspace. |
| `post_paste_ms` | `80` | Wait after pasting, before moving the caret. |
| `restore_clipboard_ms` | `300` | Wait before the previous clipboard is restored. |
| `apps` | none | Per-app rules, see below. |

Per-app rules match on the bundle ID with a regular expression. Each rule can override any timing value or turn expansion off for that app:

```yaml
apps:
  - match: 'com\.microsoft\.VSCode'
    key_delay_ms: 20
    backspace_settle_ms: 120
  - match: 'com\.example\.SomeApp'
    disabled: true
```

Electron editors tend to drop synthetic key presses that arrive too close together, so they usually need a larger `key_delay_ms`.

### Snippets: `match/*.yml`

```yaml
matches:
  - trigger: "cll"
    replace: "console.log($|$)"

  - trigger: "hhdate"
    replace: "{{today}}"
    vars:
      - name: today
        type: date
        params:
          format: "%b %d"
```

| Field | Meaning |
|---|---|
| `trigger` / `triggers` | Text that expands as soon as it is typed. |
| `replace` | The text to insert. `$|$` marks where the caret ends up. |
| `label` | Title shown in the search bar instead of the replacement text. |
| `search_terms` | Extra words that find the match in the search bar. |
| `vars` | Variables used in `replace` as `{{name}}`. |

A match without a trigger can only be inserted from the search bar. A file-level `filter_class` (a regular expression on the bundle ID) limits every trigger in that file to matching apps, and `global_vars` defines variables for all matches. Files whose name starts with `_` are skipped.

Variable types: `date` (`format`, `offset`), `shell` (`cmd`, `trim`), `clipboard`, `echo` (`echo`) and `random` (`choices`).

Not supported: `regex` triggers, forms, images, and `word: true`.

### Prompts

Every `.md` or `.txt` file in a prompt folder appears in the search bar, named after the file. Subfolders are scanned at every level, and a prompt's subfolder path is shown on its row and is searchable. Hidden files and folders, names starting with `_` and symlinked subfolders are skipped.

Inserting a prompt pastes the whole file as written.

## Search bar keys

| Key | Action |
|---|---|
| ↑ / ↓ | Move the selection |
| Enter | Insert the selected item |
| ⌥1 to ⌥9 | Insert that row directly |
| ⌘Enter | Insert the typed text as is |
| Tab | Show or hide the preview of the selected item |
| Esc | Close |

While the preview is showing:

| Key | Action |
|---|---|
| ↑ / ↓, Page Up / Page Down | Scroll |
| ← / → | Previous or next item |
| ⌘C | Copy the selection, or the whole item when nothing is selected |

Closing the bar from the preview reopens it on the same item next time; closing it from the list does not.

## Development

```sh
swift test
```

The `ExpanderCore` module holds config loading, trigger matching, variable rendering and search, and has no dependency on system permissions, so it is covered by unit tests. The `ExpanderPlus` module is the app: event tap, injector, search panel and menu bar item.

The log is at `~/Library/Logs/ExpanderPlus.log`. It records trigger names and character counts, never what you type.

## Limitations

- Insertion relies on fixed delays; a busy app can still miss a key press, in which case raise the delays for that app.
- The paste shortcut is sent as the physical V key, so keyboard layouts that move V are not handled.
- Markdown tables are shown as plain monospaced rows in the preview.
