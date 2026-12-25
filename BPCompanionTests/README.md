# Unit tests — connect once in Xcode

`DietLogicTests.swift` is not part of any target yet, so it has never run.

1. File › New › Target… › **Unit Testing Bundle**, name `BPCompanionTests`, target to be tested: BPCompanion.
2. Delete the template test file Xcode creates and add `DietLogicTests.swift` from this folder to the new target.
3. Product › Test (⌘U).

The file starts with `@testable import BPCompanion`; if the module name differs, change it there.
