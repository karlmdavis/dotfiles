# Tailscale exit node on iPhone and iPad: on everywhere except at home

Tailscale has no "trusted network" setting
  ([tailscale#3302](https://github.com/tailscale/tailscale/issues/3302)).
On macOS this repo fills the gap with `tailscale-exit-node-auto`.
On iOS and iPadOS nothing can be installed to do the same, so it is done with the Shortcuts app,
  using the actions Tailscale provides
  ([Tailscale docs](https://tailscale.com/docs/features/mac-ios-shortcuts)).

These steps are done by hand, once on each device.
They are not managed by chezmoi.

## 1. The shortcut

In Shortcuts, create a shortcut named **Exit Node Reconcile**:

1. **Get Network Details**: get **Network Name** of **Wi-Fi**.
2. **If** *Network Name* **is** `<home Wi-Fi name>`:
   - Tailscale: **Stop Using Exit Node**
3. **Otherwise**:
   - Tailscale: **Use Exit Node**, set to `eddings`
4. **End If**

On cellular there is no network name, so the shortcut takes the "Otherwise" branch and turns the
  exit node on, which is what is wanted.

If the home network has more than one Wi-Fi name, nest a second **If** inside "Otherwise" for the
  other name.

## 2. The automations

In Shortcuts → Automation, add each of these.
For every one: choose **Run Immediately**, turn **Notify When Run** off, and set the action to
  **Run Shortcut** → *Exit Node Reconcile*.

| Trigger | Setting | Why |
| --- | --- | --- |
| Wi-Fi | Network: *Any Network*, when *joined* | Arriving home, or joining any other Wi-Fi. |
| Wi-Fi | Network: `<home Wi-Fi name>`, when *disconnected* | Leaving home onto cellular. |
| App | One or two apps opened every day, *Is Opened* | Backstop, see below. |

## 3. Known limit: the device must be unlocked

Tailscale treats the exit node actions as sensitive, and iOS runs them only while the device is
  unlocked.
Walking out of the house with the phone locked in a pocket can therefore leave the exit node
  **off** until something runs the shortcut again.
The app-opened automation is there for that: the first time one of those apps is opened, the
  phone is unlocked, and the shortcut runs.

The failure in the other direction (exit node still on at home) costs nothing but a detour
  through `eddings`.

## 4. Changing the exit node by hand

The Wi-Fi automations run only when the network changes, so an exit node turned on or off by hand
  in the Tailscale app stays that way until the next change.
That matches `tailscale-exit-node-auto` on macOS.

The app-opened backstop is the exception: it sets the exit node again every time one of those apps
  is opened.
Leave the backstop out if a manual choice should always last until the network changes, at the
  price of the gap described above.

## 5. Check that it works

1. At home on Wi-Fi: the Tailscale app shows no exit node.
2. Turn Wi-Fi off with the phone unlocked: within a few seconds the Tailscale app shows `eddings`
     as the exit node.
3. Turn Wi-Fi back on: the exit node clears.
4. Repeat step 2 by walking out of range with the phone locked, then unlock it and open one of the
     backstop apps: the exit node should come on at that point at the latest.
