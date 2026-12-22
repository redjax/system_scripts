# Software Inventory

Generate a Software Bill of Materials (SBOM) in JSON or [CycloneDX](https://cyclonedx.org/) format from package managers detected on the system.

Supported managers:

- Linux (`apt`/`dnf`/`pacman`)
- [Homebrew]()
- [Snap]()
- [Flatpak]()
- [uv](https://docs.astral.sh/uv)
- [npm]()
- [pnpm]()
- Binaries in standard/popular paths:
  - `~/.local/bin`
  - `~/bin`
  - `/usr/local/bin`
  - `/opt/bin`

Can output results as plaintext (`stdout`), JSON, or CycloneDX. Output can be passed to a file with `-o path/to/some-filename.[json | cyclonedx]`. By default, the application prints plaintext to the terminal's `stdout`.
