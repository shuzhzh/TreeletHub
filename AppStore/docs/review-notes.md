# App Review notes

See `fastlane/metadata/review_information/notes.txt`.

Architecture: phone apps work as a local honeycomb launcher. Mac remote launch needs the Mac companion on the same LAN. No TreeletHub account.

Mac App Store binary is sandboxed and omits keyboard launcher, remote input injection, and the Codex CLI bridge. The website Direct build uses a separate bundle id `com.treelet.TreeletHub-Mac.direct` so it can sit beside the Mac App Store app.
