# Third-party notices

The MIT license in [`LICENSE`](LICENSE) covers the packaging, launcher, installer, documentation and
maintenance work authored by **DOCXA**. It does **not** relicense upstream components.

This repository redistributes the following third-party components in its release payload
(`opencode-termux-backup-*.tar.gz`). They remain the property of their respective projects and are
governed by their own licenses:

| Component | What is redistributed | License / upstream |
|---|---|---|
| **OpenCode** v2.1.4 | `opencode` binary (glibc/Bun build) | see https://github.com/sst/opencode |
| **Termux GLIBC** runtime | snapshot of `$PREFIX/glibc` (`glibc` 2.44, `glibc-runner` 2.0-3 and dependencies) | see https://github.com/termux-pacman/glibc-packages |

The Termux GLIBC snapshot contains many individual packages (coreutils-glibc, bash-glibc,
curl-glibc, …); their license texts ship inside the payload under
`$PREFIX/glibc/share/licenses/` and `$PREFIX/glibc/share/doc/`, as installed by the package manager.

If you are an upstream maintainer and want a component removed from a release, open an issue and it
will be handled.