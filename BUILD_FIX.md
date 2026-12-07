# Android Release build fix

The GitHub Actions workflow now installs JDK 17 and applies a Gradle init script that sets every KotlinCompile task to JVM target 11. This aligns Kotlin compilation with Android Java compilation and resolves the reported `compileReleaseJavaWithJavac (11)` vs `compileReleaseKotlin (1.8)` validation failure. The build still treats JVM target validation as an error, so a future mismatch is not silently hidden.

The Flutter Android project is generated in CI because this source archive does not include an `android/` directory.
