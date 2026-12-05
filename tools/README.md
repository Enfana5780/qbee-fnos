# fnpack binaries

`build.sh` automatically selects the binary matching the current platform:

| File | Platform |
| --- | --- |
| `fnpack-darwin-arm64` | macOS Apple Silicon |
| `fnpack-darwin-amd64` | macOS Intel |
| `fnpack-linux-amd64` | Linux x86_64 |
| `fnpack-linux-arm` | Linux ARM64 |
| `fnpack-windows-amd64.exe` | Windows x86_64（需在 Git Bash / MSYS2 中运行 build.sh） |

`fnpack` 是 fnOS 官方 1.3.4 工具。如果系统里已经安装了 `fnpack`，`build.sh`
会优先使用 PATH 中的版本。

也可以手动指定：

```bash
FNPACK_BIN=/path/to/fnpack ./build.sh
```

如果是在 NAS 上构建，把整个项目复制到 fnOS 后，使用
`tools/fnpack-linux-amd64` 即可。
