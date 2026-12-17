# FBANK by VINC — Material You UI (Godot 4.8)

## Included screens
- Animated-style splash/loading view and API status probe
- Sign-in screen
- Home dashboard with server-sourced balance and recent activity
- Accounts list
- Activity list
- Internal F-Bucks transfer form
- Profile and sign-out
- Appearance settings: system/light/dark and 9 accent presets
- Support information
- Developer diagnostics
- Role-gated admin screen backed by `/v1/admin/users`
- Bottom navigation for Home, Accounts, Activity and Profile

## Open
Open `client/project.godot` in Godot 4.8 and run the project.

## API notes
The UI uses the API routes present in `server/app/main.py`. Login requires an existing user. Invitation registration, password recovery, notification delivery, and admin mutations are not implemented by the current API, so the UI does not pretend those actions work.

The balance is displayed only after `/v1/accounts` returns an account. No demo balance is fabricated. Transfer requires the recipient account UUID and uses the API's idempotency header.

## Local testing
Set `BASE_URL` in `config/app_config.json` (server root, without `/v1`) or enter the address in the app. Use HTTPS for any server outside your home network.


## v0.3.0 local preview and motion update

- Splash logo uses a scale/fade entrance tween.
- Page content uses a short fade + vertical slide transition.
- Sign-in screen includes **Continue with local demo** and **Developer menu · local tools**.
- Local demo is an explicit client-only preview session. It uses mock profile/account/transaction data in memory, never writes to PostgreSQL, and disables transfers/admin API actions.
- Developer menu lets you replace the demo display name and demo balance quickly, reset sample data, and exit the local preview.
- A `LOCAL PREVIEW` marker is shown on the home screen.

### Material You system palette behavior

`ThemeManager` now checks for an optional Android Godot singleton named `FBANKSystemTheme`:
- `get_accent_color()` should return a Godot `Color` or a color string such as `#6750A4`.
- `is_dark_mode()` should return a boolean.

If the Android bridge is not installed or does not return a valid accent, FBANK falls back to Pixel Purple (`#6750A4`) and light mode in `system` appearance. The Godot project does not expose Android 12+ Material You dynamic wallpaper colors directly, so actual OS accent extraction requires a native Android plugin implementing that bridge. The Settings screen reports whether the system accent bridge is active. Manual light/dark and nine preset colors remain available.

This is a local development build, not a production banking client. Demo balances are fictional community points and must never be treated as money or real account balances.

## v1.3.1 Material motion and icon polish

- Added a coordinated motion pass for screen transitions, cards, action tiles, buttons and focused form fields.
- Bottom navigation now reveals the selected destination as an expanding Material-style capsule, with a delayed label fade-in.
- Added local vector icon assets for Home, Accounts, Activity, Profile, Send and related actions under `assets/icons/material/`.
- Theme changes animate the app background instead of switching it abruptly; the active page is rebuilt with its normal entrance transition.
- Added additional global theme colors and LineEdit style defaults for more consistent controls.

The supplied ZIP did not contain a Material Symbols font or icon files, so the client now includes lightweight local SVG vector icons with a Material-style visual language. These are tintable and require no network connection at runtime.


## v1.3.2 UI rebuild

The main navigation now uses horizontal page transitions: moving to a later destination slides the old page left and the new page in from the right; moving to an earlier destination reverses the direction. The bottom bar has four equal-width destinations with centered icons and a selected capsule/label treatment. Page cards, navigation selection, buttons, and toast messages use eased Tween animations.

The icon SVGs are theme-tinted vector assets. Dark mode uses light foregrounds on elevated dark surfaces. Profile access is represented by an account-circle icon in the top bar and a larger avatar on the Profile page.

Before release, run the project in Godot 4.8 at the target Android aspect ratios and check touch interaction, safe areas, font scaling, and scroll behavior.

## v1.3.3 brand and layout stability

- Fixed the home balance card drift by removing position and scale tweens from cards controlled by Godot layout containers. Cards now use a subtle opacity entrance without fighting VBox layout.
- Each newly opened page resets its own scroll position to the top while preserving the horizontal page-slide transition.
- Toast messages are positioned in a dedicated bottom lane above the navigation bar, wrap long text, and use a generation guard to prevent stale timers hiding newer messages.
- Added FBANK and VINC vector identity assets, a card mark, and 512/192/96px app icon exports. The splash and top bar use the FBANK identity; Settings previews the logos.
- The existing navigation icon artwork is intentionally unchanged.

### Brand assets

`client/assets/branding/` contains SVG masters (`fbank_mark.svg`, `fbank_wordmark.svg`, `vinc_logo.svg`, `card_logo.svg`, `app_icon.svg`) and PNG exports for use in store listings and platform packaging. The project icon is configured to `app_icon.png`. Android adaptive launcher icon configuration may still need to be assigned in the Android export preset.


## v1.3.5 — animated mascot and personal artwork

- Splash screen now displays the supplied animated mascot instead of the legacy static logo.
- The mascot is larger in the app header and sign-in header, with its outline adapting to light/dark foreground and cheek marks adapting to the selected accent.
- The supplied GIF is split into transparent PNG frames because Godot's runtime UI uses frame textures and a Timer rather than relying on direct GIF playback.
- Put personal images in `assets/easter_eggs/`. See its README. Files placed there are assets only; a UI trigger and display widget must be wired for each easter egg.
