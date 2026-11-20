<div align="center">

<img src="docs/icon.png" width="128" alt="Burrow icon">

# Burrow

**A fast, native macOS file manager built for developers. 🐇**

Finder's look and feel, plus instant search that skips `node_modules`, git and worktree awareness, a Claude Code mascot, a preview pane and themes, in one 0.9 MB binary with zero dependencies.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-0-brightgreen)
![Binary](https://img.shields.io/badge/binary-0.9%20MB-blue)
![Idle CPU](https://img.shields.io/badge/idle%20CPU-0.0%25-orange)

<img src="docs/lofi.jpg" width="820" alt="Burrow in the Lofi theme, grid view, with the anime girl typing in the corner">

</div>

## 🔥 Why Burrow

- ⚡ **Folders open at once.** Listing uses `getattrlistbulk`, one kernel call per batch of files with no per-file `stat`. The first rows show while the rest stream in.
- 🔎 **Search skips the junk.** `node_modules`, `.git`, `build`, `dist`, `DerivedData`, caches, `~/Library` and hidden folders in home never reach the index. The index is one memory-mapped file, so it loads instantly and costs no dirty memory. FSEvents keeps it current, including changes made while Burrow was closed.
- 🧊 **Nothing slow touches the main thread.** Listing, indexing, search, git, thumbnails, previews and file operations all run in the background. When idle, Burrow sits at 0.0% CPU, animations included.
- 🪶 **0.9 MB, no dependencies.** Plain Swift and AppKit, built with one `swiftc` call. No Electron, no web views, no packages.

## 🚀 Install

```sh
git clone https://github.com/kratos-respawned/burrow.git
cd burrow
./build.sh install
```

You need the Xcode command line tools (`xcode-select --install`). The script runs the index self-check, builds, signs and copies Burrow to `~/Applications`, then starts it. For text search inside files, also run `brew install ripgrep`.

## ✨ What it does

<img src="docs/list.jpg" width="820" alt="Burrow list view in the default theme">

### 📁 Finder, but quicker

List and grid views, tabs, back and forward, a clickable path bar, Quick Look on Space, drag and drop with other apps, rename, duplicate, Trash with Put Back, Open With, and selection-aware right-click menus. Right-click a folder to pin it to Favorites.

### 🔎 Search

`⌘F` searches file names across your home folder and `/Applications`, ranked by match, then by how recently a file changed, then by how shallow it is. **Here** limits it to the current folder and **All** searches everywhere. `⌘⇧F` searches inside files with ripgrep, which honours `.gitignore`.

### 🌳 Git and worktrees

Inside a repo the status bar shows the branch, changed files and ahead/behind counts. The branch comes straight from `.git/HEAD`, and the counts come from a background `git status`. A linked worktree shows which repo it belongs to, with a menu of its sibling worktrees to jump between.

### 🦀 Claude Code mascot

Folders where a Claude Code session is working get a small pixel mascot that walks while Claude works. The status bar shows the session for the current folder, whether it is working or idle, and how many other sessions are working elsewhere. Sessions are read from `~/.claude/sessions`. `⌘⇧C` starts Claude in the current folder.

### 👀 Preview pane

`⌘⇧P` opens a side pane with Quick Look for documents and images, and plain text for code.

### 🎨 Themes

<img src="docs/theme-store.jpg" width="420" alt="Theme Store">

The Theme Store (`⌘⇧,`) ships five themes:
- **Burrow**: the default orange theme.
- **Kitty Corner**: pixel cats playing with yarn in the corner.
- **Lofi**: an anime girl typing in headphones.
- **Midnight**: a blue theme.
- **Matcha**: a green theme with a lofi frog.

You can add your own wallpaper or corner GIF, or install a theme from a link to its `theme.json`. Corner art stays behind your files, runs in Core Animation at 0.0% CPU, and pauses when the window is hidden or Reduce Motion is on.

<details>
<summary><b>Make a theme</b></summary>

<br>

A theme is a folder in `~/.config/burrow/themes/` holding a `theme.json` and its images:

```json
{
  "name": "Sakura",
  "author": "you",
  "font": "JetBrains Mono",
  "radius": 6,
  "light": { "background": "#FFF8FA", "surface": "#FFFFFF", "sidebar": "#FCEFF3", "border": "#F2DCE3",
             "outline": "#3A2430", "text": "#3A2430", "muted": "#8E7280", "hover": "#FDE8EF", "accent": "#E0507F" },
  "dark":  { "background": "#1A1216", "surface": "#21171C", "sidebar": "#1D1419", "border": "#33252C",
             "outline": "#3D2C34", "text": "#F2E4EA", "muted": "#A28C96", "hover": "#2A1D23", "accent": "#FF6FA3" },
  "wallpaper": { "image": "wallpaper.jpg", "opacity": 0.2, "place": "right" },
  "critter": { "image": "corner.gif", "height": 84, "corner": "bottom-right" }
}
```

- `radius` is 0 to 16.
- `place` is `fill`, `fit`, `left` or `right`.
- `critter` takes an `image` (GIF, APNG or WebP) or `"sprite": "cats"`.
- Image names must be plain file names next to `theme.json`.
- Text on the accent colour switches to dark automatically when light text would be hard to read.
- Themes installed from a link must use https. The `theme.json` may be up to 64 KB and each image up to 12 MB.

</details>

## ⌨️ Keys

| Key | Does |
| --- | --- |
| `⌘ ←` `⌘ [` | Back |
| `⌘ →` `⌘ ]` | Forward |
| `⌘ ↑` | Enclosing folder |
| `⌘ ↓` | Open selection |
| `Space` / `⌘ Y` | Quick Look |
| `⌘ 1` `⌘ 2` | List or grid |
| `⌘ F` / `⌘ ⇧ F` | Find by name / find in files |
| `⌘ T` / `⌘ W` | New tab / close tab |
| `⌘ ⇧ N` | New folder |
| `⌘ ⌫` | Move to Trash |
| `⌘ ⌥ C` | Copy path |
| `⌘ ⌥ V` | Move copied items here |
| `⌘ ⌥ T` / `⌘ ⌥ E` / `⌘ ⇧ C` | Open in terminal / editor / start Claude here |
| `⌘ ⇧ P` | Preview pane |
| `⌘ ⇧ .` | Show hidden files |
| `⌃ ⌘ S` | Toggle sidebar |
| `⌘ ⇧ G` | Go to folder |
| `⌘ ⇧ H` `⌘ ⇧ D` `⌘ ⌥ L` `⌘ ⇧ A` `⌘ ⇧ W` | Home, Desktop, Downloads, Applications, Work |
| `⌘ ⇧ ,` | Theme Store |

The arrow shortcuts give way while you type in a text field, so `⌘ ←` there still jumps to the start of the line.

## ⚙️ Config

`~/.config/burrow/config.json` (`⌘ ,` opens it):
- `terminal`, `editor`: bundle ids. They default to Ghostty and WebStorm.
- `font`, `rowHeight`, `foldersFirst`
- `favorites`
- `searchRoots`, `skippedFolderNames`, `skippedPaths`, `skipHiddenFoldersInHome`

## 🔒 Permissions

- `build.sh` signs Burrow with the first Apple Development identity in your keychain, so macOS keeps its folder permissions across rebuilds. Without one it signs ad hoc, and each rebuild resets them.
- Burrow makes no network calls, except when you install a theme from a link.

## 🙏 Credits

[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) is bundled under the SIL Open Font License (`Resources/Fonts/JetBrainsMono-OFL.txt`). The corner art is original and is generated by the scripts in `Art/`.

## License

Personal, non-commercial use only. No redistribution, no ports or clones, and no AI-assisted copying. See [LICENSE](LICENSE).
