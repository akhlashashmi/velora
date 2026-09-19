allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Some Flutter plugins (e.g. flutter_pcm_sound) pin an outdated compileSdk in
// their own build.gradle while pulling AndroidX deps that require 34+. Lift
// any subproject below 34 to the app's compileSdk (36). Registered before the
// evaluationDependsOn(":app") block below, which triggers early evaluation.
subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android")
        if (ext is com.android.build.gradle.BaseExtension) {
            val api = ext.compileSdkVersion
                ?.removePrefix("android-")
                ?.toIntOrNull() ?: return@afterEvaluate
            if (api < 34) {
                ext.compileSdkVersion(36)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
