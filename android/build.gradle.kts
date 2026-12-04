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
subprojects {
    project.evaluationDependsOn(":app")
}
subprojects {
    if (project.name != "app" && !project.state.executed) {
        afterEvaluate {
            if (plugins.hasPlugin("com.android.library")) {
                extensions.findByName("android")?.let { androidExt ->
                    androidExt.javaClass.methods.firstOrNull {
                        it.name == "setCompileSdkVersion" &&
                            it.parameterCount == 1 &&
                            it.parameterTypes[0] == Int::class.javaPrimitiveType
                    }?.invoke(androidExt, 36)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
