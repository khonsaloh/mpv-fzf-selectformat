# mpv-fzf-selectformat

[![Lint](https://github.com/khonsaloh/mpv-fzf-selectformat/actions/workflows/lint.yml/badge.svg)](https://github.com/khonsaloh/mpv-fzf-selectformat/actions/workflows/lint.yml)

On-demand `fzf`-style quality and video track selector for **mpv** (Desktop, Termux, and mpv-android).

## Highlights

- **Zero background overhead:** Does not spawn `yt-dlp` on `start-file` unless requested (`fetch_on_start=no` by default).
- **Hybrid engine:** Uses `yt-dlp -J` asynchronously for web URLs (YouTube, etc.) and switches video tracks instantaneously (`vid`) for multi-bitrate HLS/M3U8 streams without reloading.
- **Preserves audio language preferences:** Respects custom `bestaudio[...]` selectors already present in `ytdl-format`.
- **Universal compatibility:** Works on Desktop, Termux, and `mpv-android` without `mp.input`.

## Installation

```sh
git clone https://github.com/khonsaloh/mpv-fzf-selectformat.git
cd mpv-fzf-selectformat
./install.sh
```

## Keybindings (when open)

| Key | Action |
| :--- | :--- |
| `Ctrl+F` | Toggle quality selector |
| Type text | Fuzzy filter (e.g. `1080 av1`, `720 60`, `opus`, `hdr`) |
| `Up` / `Down` / `Ctrl+P` / `Ctrl+N` | Move cursor |
| `Enter` | Apply selected quality and resume at current timestamp |
| `Esc` / `Ctrl+C` | Close |
