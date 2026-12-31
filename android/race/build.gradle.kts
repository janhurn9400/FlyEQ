// RACE protocol for FlyEQ on Android: Kotlin mirror of RaceKit (framing, Flycc channel, outgoing guard,
// Airoha PEQ, custom slots, session). Plain JVM, so the tests run without a device.
plugins {
    alias(libs.plugins.kotlin.jvm)
}

kotlin { jvmToolchain(17) }

dependencies {
    implementation(libs.kotlinx.coroutines.core)
    // Preset files (.flyeq / .flyeqlib): the JSON tree API only, no compiler plugin.
    implementation(libs.kotlinx.serialization.json)
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.kotlinx.serialization.json)
}

// The example sentences of the help search, the same file RaceKit is generated from.
tasks.processResources { from(rootProject.file("../shared/help-examples.json")) }

tasks.test {
    // Shared test vectors with the Python CLI and RaceKit.
    systemProperty("fixtures", rootProject.file("../shared/fixtures").absolutePath)
}
