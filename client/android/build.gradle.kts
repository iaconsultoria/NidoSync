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

    // Fuerza que TODOS los módulos Android (también los de los plugins) compilen
    // contra API 36. Algunos plugins antiguos (p. ej. file_picker 8.x) fijan su
    // propio compileSdk en 34, pero una dependencia transitiva
    // (flutter_plugin_android_lifecycle) exige compilar contra 36 o superior.
    // Se hace por reflexión para no depender de las clases de AGP en este script.
    afterEvaluate {
        val androidExt = project.extensions.findByName("android")
        if (androidExt != null) {
            try {
                androidExt.javaClass
                    .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                    .invoke(androidExt, 36)
            } catch (_: Exception) {
                // El subproyecto no expone compileSdkVersion(int): se ignora.
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
