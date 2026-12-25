# Publish the dedicated server fork

1. Run the [tests and build](../README.md#build-and-test). Keep the HostForge review ZIP separate.
2. Open [Palworld Mod Uploader](https://github.com/pocketpairjp/PalworldModUploader/releases/latest) with Steam running and signed into an account that owns Palworld. Click **Create New Mod → Lua** without holding Shift. This registers a new Workshop item. Keep the uploader’s item metadata, including `.workshop.json`.
3. Extract the **contents** of `dist/SharedXPPoolServer-1.0.1-Workshop.zip` directly into that new item folder. Replace its template Info.json, thumbnail and Scripts folder. Info.json and Scripts must be siblings, with no extra enclosing directory.
4. Click **Reload** and select **(SERVER) Shared XP Pool**. A disabled install-rule editor is expected for a custom server rule. Verify the only rule is Lua, `"IsServer": true` and `"Targets": ["./Scripts"]`. Keep `UE4SSExperimentalPW` as the dependency. If you edit the item in the GUI, double-check the JSON before upload.
5. Use **Upload To Steam**. Review the title and preview, paste the [description](steam-workshop-description.bbcode) into the Workshop listing and choose visibility. Under **Add/Remove Required Items**, add [UE4SS](https://steamcommunity.com/sharedfiles/filedetails/?id=3625223587). A host must be able to download the item for it to work in the panel.
6. Add the new item in HostForge, disable any other copies, restart and run the [live checks](../README.md#verify-on-a-test-world). Use a backed-up world. Do not claim live compatibility until verified.

For updates, reuse the uploader’s existing item folder and increase the package version. GitHub commits and GitHub releases do not update Steam.

See Pocketpair’s [uploader instructions](https://github.com/pocketpairjp/PalworldModUploader/blob/main/PalworldModUploader/docs/en/03-ModUploader.md) and [install rule reference](https://github.com/pocketpairjp/PalworldModUploader/blob/main/PalworldModUploader/docs/en/04-Tech.md).
