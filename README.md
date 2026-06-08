# laz_xojo_indexer

A high-performance Lazarus / Free Pascal port of the Go-based `xoji-project-parser` tool. 

`laz_xojo_indexer` serves as a dual-mode utility for Xojo developers to parse, index, and map code structure. It is designed to optimize large Xojo codebases for AI assistant contexts (like Claude/Antigravity), reducing context token sizes by 5-8x by maintaining a fresh, queryable structural index rather than reading full text files.

## Features

1. **Dual-Mode Operation**:
   - **CLI Mode**: Triggered automatically when run with arguments (e.g. `setup`, `index`, `check`). Excellent for automated build steps, pre-task hooks, and continuous integration.
   - **System Tray Mode**: Runs silently in the background when launched with no arguments. Places a tray icon in the Windows notification area, allowing you to quickly monitor the index or trigger a rebuild.
2. **Visual Report Window**:
   - Double-clicking the tray icon or selecting **Show Report** from the context menu displays a detailed structural map of your project.
   - Displays all parsed project files in a list and provides a hierarchical TreeView of their internal entities:
     - Classes, Modules, and Interfaces.
     - Controls (within Windows).
     - Methods, Properties, Events, Constants, Enums, and Hooks with their **exact line numbers**.
3. **Tray Notifications**:
   - Displays a Windows system balloon toast notification upon successful indexing, summarizing files processed, methods, properties, and events mapped.

---

## Commands (CLI Mode)

```cmd
laz_xojo_indexer.exe <command> [options] [path]
```

### 1. `setup`
Initializes indexing files for a target project path.
```cmd
laz_xojo_indexer.exe setup "C:\path\to\your\xojo_project"
```
* Creates a `.xojo_index/` directory.
* Creates `CLAUDE.md` directing AI assistants to use the indexer.
* Sets up a pre-task hook script.

### 2. `index`
Builds or rebuilds project indexes.
```cmd
laz_xojo_indexer.exe index "C:\path\to\your\xojo_project"
```
* Options: `--file <path>` performs an incremental index on only the specified file if changed.

### 3. `check`
Checks if the local index is fresh or needs rebuilding based on SHA-1 file hashes.
```cmd
laz_xojo_indexer.exe check "C:\path\to\your\xojo_project"
```
* Returns exit code `0` if indexes are fresh, or `1` if stale.

---

## Compilation

You can compile the application using Lazarus' command-line builder `lazbuild`. A helper build script is included:

```cmd
build.bat
```

This runs:
```cmd
"C:\Users\sjedt\LazarusFPC\lazarus-4.6-0\lazbuild.exe" laz_xojo_indexer.lpi
```

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
