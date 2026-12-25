# BP Companion Home Screen widget — Xcode setup (one time)

The app already writes a small summary (latest blood pressure, today's calories and water) to the
shared App Group `group.com.jaisungnoh.BPCompanion` whenever it goes to the background or opens.
A widget extension and the App Group have to be added in Xcode; these steps cannot be done from
the command line without risking the project file.

1. **File › New › Target… › Widget Extension.** Name it `BPCompanionWidget`.
   Uncheck "Include Live Activity" and "Include Configuration App Intent". Activate the scheme if asked.
2. Delete the template Swift files Xcode created in the new target's folder, and add the files from this
   repository folder `BPCompanionWidget/BPCompanionWidget.swift` to the widget target instead
   (Target Membership: BPCompanionWidget only).
3. Select `BPCompanion/Utilities/WidgetSnapshot.swift` and tick **BPCompanionWidget** under Target
   Membership as well, so the app and the widget share the same struct.
4. **App Group:** in Signing & Capabilities, for BOTH the BPCompanion target and the
   BPCompanionWidget target, click **+ Capability › App Groups** and add
   `group.com.jaisungnoh.BPCompanion` (same string in both).
5. Set the widget target's deployment target to iOS 17.0 and build. Add the widget from the Home Screen
   (long-press › + › BP Companion). Open the app once so it writes the first summary.

If the group name differs, change `appGroup` in `WidgetSnapshot.swift`.
