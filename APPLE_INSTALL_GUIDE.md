# PARRY AI — macOS (.dmg) & iOS (.ipa) Download & Install Guide

Both apps are pre-configured to connect directly to your VPS backend:
`http://178.92.120.250:3001`

---

## 1. Download from GitHub Actions

1. Open your repository's **Actions** tab:
   `https://github.com/vdinesh124/PARRY-AI/actions`
2. Click the latest green **Build macOS DMG & iOS IPA** run.
3. Scroll down to the **Artifacts** section and download:
   - `PARRY-AI-macOS-DMG` (extract the `.zip` to get `PARRY-AI-macOS.dmg`)
   - `PARRY-AI-iOS-IPA` (extract the `.zip` to get `PARRY-AI-iOS-unsigned.ipa`)

---

## 2. How to Install & Run on macOS (`.dmg`)

1. Double-click `PARRY-AI-macOS.dmg`.
2. Drag the app (`pblproto.app`) into the **Applications** folder.
3. Because the app is not notarized with an Apple Developer certificate, macOS Gatekeeper may block the first launch:
   - **Method A (GUI):** Open **Applications**, **Right-Click (Control + Click)** the app → click **Open** → click **Open** again.
   - **Method B (Terminal, if needed):**
     ```bash
     xattr -cr /Applications/pblproto.app
     open /Applications/pblproto.app
     ```
4. Once opened, it connects automatically to `http://178.92.120.250:3001` and loads all active models from your Admin Portal.

---

## 3. How to Install & Run on iPhone / iPad (`.ipa`)

Because `PARRY-AI-iOS-unsigned.ipa` is unsigned, install it using **Sideloadly** (Windows/Mac) or **AltStore**:

### Using Sideloadly (Easiest on Windows or Mac)
1. Download & open **Sideloadly** (`https://sideloadly.io/`) on your Windows PC or Mac.
2. Connect your iPhone/iPad via USB cable and tap **Trust This Computer** on the iPhone.
3. Drag `PARRY-AI-iOS-unsigned.ipa` into Sideloadly.
4. Enter your **Apple ID** and click **Start** (sign in if prompted).
5. After installation finishes, on your iPhone/iPad go to:
   **Settings → General → VPN & Device Management** → tap your Apple ID → tap **Trust**.
6. Open **PARRY AI** from your Home Screen. It will automatically connect to `http://178.92.120.250:3001`.

*(Note: Free Apple ID sideloaded apps expire every 7 days and can be refreshed in 1 click via Sideloadly/AltStore. With a paid Apple Developer account, they last 1 year.)*
