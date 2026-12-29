plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }

// Plain Kotlin on purpose: nothing here can use Android, the network or a screen.
dependencies {
    api(libs.coroutines.core)
    api(libs.serialization.json)

    testImplementation(libs.junit)
}
