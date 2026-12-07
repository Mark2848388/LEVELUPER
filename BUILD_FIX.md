# Android Release build fix (revision 2)

The previous CI script enabled `isCoreLibraryDesugaringEnabled` but could fail to add the matching `coreLibraryDesugaring` dependency when the generated Flutter Gradle Kotlin DSL file had no existing `dependencies {}` block.

The workflow now handles both `build.gradle.kts` and `build.gradle`, creates a `dependencies` block when missing, and adds `com.android.tools:desugar_jdk_libs:2.1.4`. This directly addresses the reported `:app:18DexDesugarLibRelease` error: `coreLibraryDesugaring configuration does not contain any dependencies`.

The Android project is generated in CI because this source archive does not include an `android/` directory.
