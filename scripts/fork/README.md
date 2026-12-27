# Fork release preparation

This recipe prepares assets for the fork only. It does not publish a release or create a tag. Use it after the installer change has been merged and a release has been separately authorized.

1. Fetch the fork's `custom/feature` branch and check out the authorized, locally tagged commit. The tag must be `v<version>-fork.<number>` and the commit must be on that branch and contain the verify-scope feature.
2. Install Bun 1.4.3, then run `sh scripts/fork/build-release.sh <ref>` with the fetched `custom/feature` ref. The command installs locked dependencies and refuses an existing `dist-bin` directory.
3. Run the lifecycle and project verification on native Apple Silicon and Intel macOS and native arm64 and x64 glibc Linux using the exact staged assets. Verify each asset reports the exact fork version, and check the installer pins against those asset bytes. Do not treat cross-compilation as native testing.
4. Only after separate publication authorization, create a draft release in the fork and upload the four `openspec-<platform>` assets and generated `install-<version>.sh`. Publish the release only after all assets are present and verified. The installer uses only the pinned fork release and approved HTTPS asset redirects.

After a fork release is published, download its version-specific installer from [the fork's releases](https://github.com/hubjeune/OpenSpec/releases) as a file. Inspect it, then run `sh install-<version>.sh` separately. Run the same script with `rollback` to switch to the previous verified version, or `uninstall` to remove owned runtime files. There is no `sudo` or automatic project setup.

The launcher is `~/.local/bin/openspec-fork`. It does not replace `openspec`. Fork configuration and data use separate `openspec-fork` directories. The fork disables upstream telemetry, the upstream version check and self-installer; update using the new release's pinned installer instead.

To make generated skills resolve the fork inside an agent process, start it with `openspec-fork with <agent-command>`. This changes `PATH` only for that child process and its descendants. Verify `openspec --version` in the agent's shell; an editor that cannot inherit this environment may still resolve upstream.

For project setup, run `openspec-fork config profile` and select `verify-scope` along with the other desired workflows. Then, inside the intended repository, run `openspec-fork init --scope project --profile custom` and choose a tool interactively. Review the target and any proposed legacy cleanup before allowing it; init can migrate matching legacy artifacts, including home-level Codex prompts. Do not use `--force` to bypass that review. The installer itself does not change a project.

For an existing project-local setup, inspect `openspec-fork update --dry-run --json`, then explicitly apply the reviewed update. Fork updates leave existing machine-wide skills alone unless `OPENSPEC_SKILLS_SCOPE=global` or the fork config's `skillsScope: global` explicitly selects them. To opt out, remove the workflow from the fork profile and preview and apply the project update again. Uninstall leaves configuration, projects and previously generated skills intact.
