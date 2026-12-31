allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// Flutter 3.24 uses the original SurfaceProducer callback names.
// Adapt only the generated build copy, leaving the shared pub cache intact.
project(":flutter_webrtc") {
    val original = file("src/main/java/com/cloudwebrtc/webrtc/SurfaceTextureRenderer.java")
    val adapted = layout.buildDirectory.dir("generated/legacySurface")
    val adaptSurface = tasks.register<Copy>("adaptSurface") {
        from(original)
        into(adapted)
        filter { line: String ->
            line.replace("onSurfaceAvailable()", "onSurfaceCreated()")
                .replace("onSurfaceCleanup()", "onSurfaceDestroyed()")
        }
    }
    gradle.projectsEvaluated {
        tasks.withType<JavaCompile>().configureEach {
            exclude { it.file == original }
            dependsOn(adaptSurface)
            source(adapted)
        }
    }
}
