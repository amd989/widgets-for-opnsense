# Mac App Store listing (en-US)

Text for App Store Connect. Character limits in parentheses.

## Name (30)
Widgets for OPNsense

## Subtitle (30)
DHCP, traffic, firewall rules

## Promotional text (170)
See who just joined your network, how busy the WAN is and which firewall rules are doing the work, from the menu bar or right on the desktop.

## Description (4000)
Keep an eye on your OPNsense firewall from the Mac menu bar, without opening the web UI.

Click the menu bar icon for three live views, or put any of them on the desktop in small, medium or large:

DHCP LEASES
The devices on your network, newest first, with new and reserved devices marked and a 24-hour activity line. Works with both ISC DHCP and Kea.

TRAFFIC
Live download and upload speed for your WAN, with per-interface charts for LAN, VLANs and VPNs, and running totals.

FIREWALL
Which rules are doing the work right now, as a live donut chart with evaluations per second.

QUICK SETUP
Enter your firewall's address and an API key from OPNsense (System > Access > Users), or import the key file you downloaded. Self-signed certificates are supported, since most home firewalls use one.

NO FIREWALL AT HAND?
Right-click the menu bar icon and choose Show Demo Data.

PRIVATE
The app only talks to your own firewall over its API. Nothing is sent anywhere else, there is no account, and your API key is kept in your keychain.

Widgets for OPNsense is free and open source under the MIT license: github.com/amd989/widgets-for-opnsense

Requires an OPNsense firewall you can sign in to. This app is not affiliated with or endorsed by Deciso B.V. or the OPNsense project. OPNsense is a registered trademark of Deciso B.V.

## Keywords (100)
firewall,router,DHCP,network monitor,bandwidth,menu bar,traffic,homelab,leases,Kea,LAN,WAN

## URLs
Support: https://github.com/amd989/widgets-for-opnsense/issues
Marketing: https://amd989.github.io/widgets-for-opnsense/
Privacy policy: https://github.com/amd989/widgets-for-opnsense/blob/main/PRIVACY.md

## Category
Primary: Utilities. Secondary: Developer Tools.

## Age rating
None to every content question.

## App privacy
Data not collected.

## Export compliance
ITSAppUsesNonExemptEncryption is false in Info.plist (HTTPS through the system only), so it isn't asked per build.

## Copyright
2026 Alejandro Mora

## Notes for App Review
> This is a menu bar app (no Dock icon). The popover opens by itself at first launch; after that, click the icon in the menu bar. Quit and the other options are in its right-click menu.
>
> The app monitors an OPNsense firewall, which you won't have. Right-click (or Control-click) the menu bar icon and choose "Show Demo Data": all three tabs then show sample data. "Show on Desktop" in the same menu puts a widget on the desktop, also with sample data.
>
> com.apple.security.network.server: the widgets are HTML pages served by a helper inside the app bundle on 127.0.0.1 (port 47820), shown in web views. It listens on the loopback address only, rejects requests with any other Host or Origin, and stops with the app. To see it: curl -i http://127.0.0.1:47820/health answers 200 while the app runs.
>
> com.apple.security.network.client: the user's own firewall's HTTPS API, and loading those pages.
>
> com.apple.security.files.downloads.read-only: "Import key" in the connection settings reads the API key file (*_apikey.txt) that OPNsense downloads to the Downloads folder.
>
> "Open at Login" is off until the user turns it on (SMAppService).
>
> About the name: I asked the OPNsense project (project@opnsense.org). On November 6, 2026 they replied that they prefer the "for OPNsense" form of the name and otherwise don't mind, as long as the app clearly states it isn't affiliated with them. The app's name, its About window and the description follow that. I can provide the email.

## Screenshots (design/logo/store/, 2880x1800)
Mac-Dark.png, Mac-Light.png (design/capture-app-store-screenshots.sh). Sample data, the desktop widgets at large size.
