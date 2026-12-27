# Kobo Libra 2 Charge Limit

Set a persistent charging limit from NickelMenu or KOReader. Both interfaces control the same background service. The default is off. Choose 80% once and the setting survives unplugging and restarting. Charging can resume at 75%. KOReader and compact NickelMenu also offer 70% and 90%.

**Compatibility:** Community project for Kobo Libra 2 (N418, code 388). The owner reports successful cutoff, including in standby, on a BD71828 device running firmware 4.38.23852. Other firmware and hardware revisions are unverified. A Ricoh device requires a supported charge_behaviour switch. The service uses existing Linux driver controls and does not write chip registers directly.

## Install from Releases

Back up your reader first. This experimental package installs a system service with root privileges. Disable existing charging tools, confirm normal charging and restart. Use only a release you trust. Choose the individual assets under Releases, not the automatically generated source archive.

1. Connect the reader over USB. If using KOReader, extract `libracharge.koplugin.zip` and place the entire `libracharge.koplugin` folder in `.adds/koreader/plugins/`, replacing the older copy. NickelMenu users can skip the plugin.
2. Both interfaces require `KoboRoot.tgz`. Leave it compressed and copy it to `.kobo/`. Do not overwrite another pending update. On macOS press Command-Shift-. to show hidden folders.
3. Eject, disconnect and let the Kobo complete its update. The service configures an existing NickelMenu installation. See below for compact mode. In KOReader open Tools → Libra 2 Charge.
4. Choose **Check support and save report** under Maintenance in KOReader or use the NickelMenu report action. If unsupported, leave the limit disabled. On a supported device, select **Charge limit → 80%** in KOReader or the 80% option in NickelMenu. Keep the Kobo awake for the first test with a wall charger and confirm that the charge level stabilizes. Open **Charging status** in KOReader or **Libra 2 Charge** in compact NickelMenu mode to check progress.

## Compact NickelMenu

With [NickelDBus 0.2.0](https://github.com/shermp/NickelDBus/releases/tag/0.2.0) installed, the charging controls share a single entry. Open **Libra 2 Charge** to see charging status, then choose **Options**.

- **Charging → Limit** offers 70%, 80%, 90% or Off. Pick the pair containing your choice, then select and confirm it.
- **Charging → 100% once** allows a full charge until unplugging or restarting.
- **Tools → Readings** shows the last six charging events under **Activity** or battery rest and current under **Rest & current**.
- **Tools → Maintenance** lets you save a support report or remove the charging service. Removal requires confirmation and the service refuses it while the limit is enabled.

The charging algorithm and KOReader plugin are unchanged. Only the charge service's KoboRoot.tgz needs updating if you already use compact mode.

Install NickelDBus first if needed. Copy its KoboRoot.tgz into .kobo, eject and wait for the reboot. Repeat separately with this release's KoboRoot.tgz. The two packages have the same filename. Never overwrite a pending update.

Without NickelDBus the five original entries remain available. Custom menu files are preserved. The charging logic and KOReader plugin are unchanged. Popup tests use simulated dialogs. Physical device verification is pending.

If you keep the original five entries, use **Is the charge limit on?** for status. Removing NickelDBus restores those entries on reboot. Switching menus leaves the saved limit unchanged.

## Controls and limitations

- In KOReader, **Charge limit** shows the saved maximum or Off. Tap it to choose 70%, 80%, 90% or turn the limit off. Selecting a percentage applies it immediately and cancels any one-time override. Cancel leaves it unchanged.
- **Charging status** shows the saved setting even when unplugged. A saved preference alone does not confirm the physical cutoff. If you already have the v2.2 service, replace only the KOReader plugin folder and restart KOReader.

- **Charge to 100% once** suspends the limit until unplugging or restarting. **Turn off charge limit** disables it until re-enabled.
- After requesting a pause, the service waits at least ten seconds before assessing current. Six consecutive readings within ±5 mA, at least ten seconds apart, suggest battery rest. They cannot establish continuous electrical bypass. KOReader shows the samples under **Check battery rest and current**.
- A missed power event, sleep, USB storage mode or a firmware update can interrupt monitoring. The limit cannot be enforced while powered off. If charging continues beyond the target, disconnect and check the report. If normal charging fails to resume, turn off the limit, restart and verify before further use.
- For issues, include firmware, chip and a description of what happened. Review `LibraCharge-report.txt` for personal information before sharing.

## Uninstall

Turn off the limit, confirm normal charging and wait at least ten seconds. Choose **Maintenance → Remove charge service** in KOReader. Remove the plugin folder over USB and restart. Deleting the plugin alone leaves the service installed.

In compact NickelMenu, choose **Options → Tools → Maintenance → Removal** and confirm. For the original five-entry menu, put a plain text file named `remove-libracharge` in `.adds/nm/` with the following line. Eject and choose **Remove Libra 2 Charge**. Delete the temporary file after removal and restart.

```text
menu_item :main :Remove Libra 2 Charge :cmd_output :8000:sh /usr/local/libracharge2/service.sh remove
```

## Source and tests

The service, udev rule and NickelMenu entries are in `system/`. The KOReader interface is in `libracharge.koplugin/`. The installer adds files under `/usr/local/libracharge2/` and `/etc/udev/rules.d/99-libracharge2.rules`.

From the repository root with Python 3.12+, dash and LuaJIT installed, run:

```sh
python3 build.py
python3 tests/popup.py
python3 tests/test.py
luajit tests/menu.lua
```

The build produces both archives and SHA256SUMS in `release/`. The tests use simulated devices and mocked KOReader menus.

## Acknowledgments

Inspired by [André Cheng’s e-reader charge limiter](https://github.com/chengandre/ereader-charge-limit) and the [Clara BW KOReader plugin](https://github.com/jopidovba-a11y/Charge-Limit-For-Kobo-Clara-BW-Koreader-Plugin). Independent project for [NickelMenu](https://github.com/pgaskin/NickelMenu) and [KOReader](https://github.com/koreader/koreader). Unaffiliated with Kobo.

## License

[MIT License](LICENSE) © 2026 Joris Overmeer.

## Maintainer release workflow

Push a version tag such as `v2.3.0` to run the release workflow. Ordinary branch pushes do not publish anything. The workflow builds from the tagged commit, runs simulated device and menu tests, verifies checksums, and creates a stable GitHub release with the two installation archives and SHA256SUMS. It uses the repository's built-in token. Use a new version for each release.

Optionally commit `release-notes/vX.Y.Z.md` before tagging. If absent, GitHub generates the release notes. Check the Actions tab for logs and the Releases page for the downloads. Review changes before pushing the tag because successful builds publish immediately.
