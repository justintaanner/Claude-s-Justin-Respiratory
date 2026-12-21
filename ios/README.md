# Frame Finder: iPhone app

`FrameFinderApp.swift` is the whole app. It opens the Frame Finder website, so every update to the site
shows up in the app without rebuilding it. On top of the site it:

- takes the photo with the iPhone's real camera, zoomed to the frame you picked, at full quality
  (sharp, with the real shutter speed and ISO in the Specs frame);
- saves the finished photo straight to Photos.

You need a Mac with Xcode (free from the Mac App Store), your iPhone and a USB-C cable.

## Make the project (once)

1. Open Xcode › **Create New Project** › **iOS** › **App** › Next.
2. Product Name: `Frame Finder`. Team: your Apple ID (Add Account… if it's empty). Interface: **SwiftUI**.
   Language: **Swift**. Testing: None. Storage: None. Next, and save it anywhere.
3. In the list on the left, click **ContentView.swift**, press Delete, choose **Move to Trash**.
4. Click **Frame_FinderApp.swift**. Select all its text and delete it. Paste in all of
   [FrameFinderApp.swift](FrameFinderApp.swift) (open it on GitHub, click **Raw**, select all, copy).
5. Click the blue **Frame Finder** project at the top of the list, then the **Frame Finder** target:
   - **General** › iPhone Orientation: tick **Portrait** only.
   - **Info** › hover any row, click **+**, and add these two (type the start of the name and pick it):
     - `Privacy - Camera Usage Description`: `Frame Finder uses the camera to find and take your shot.`
     - `Privacy - Photo Library Additions Usage Description`: `Frame Finder saves your photos to Photos.`
   - **Signing & Capabilities**: Team is your Apple ID. If it says the bundle identifier is taken,
     change it to something of your own, like `com.yourname.framefinder`.

## Put it on your iPhone

1. Plug the iPhone into the Mac. Tap **Trust** on the phone if it asks.
2. On the iPhone: Settings › Privacy & Security › **Developer Mode** › on. It restarts; confirm.
3. In Xcode, pick your iPhone at the top (next to the ▶ button), then press **▶**.
4. The first time, the iPhone says the developer isn't trusted: Settings › General ›
   **VPN & Device Management** › your Apple ID › **Trust**. Then open Frame Finder.

With a free Apple ID the app stops opening after **7 days**. Plug in and press ▶ again to renew it.
A paid Apple Developer account ($99 a year) makes it last a year and lets you share it with TestFlight.
