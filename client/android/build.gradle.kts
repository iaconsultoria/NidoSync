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
// Fuerza que TODOS los módulos Android (también los de los plugins) compilen
// contra API 36. Algunos plugins antiguos (p. ej. file_picker 8.x) fijan su
// propio compileSdk en 34, pero una dependencia transitiva
// (flutter_plugin_android_lifecycle) exige compilar contra 36 o superior.
// Se hace por reflexión para no depender de las clases de AGP en este script.
// Si el subproyecto ya está evaluado (lo fuerza evaluationDependsOn más abajo),
// se aplica al momento; si no, en afterEvaluate (evita el error "already evaluated").
fun org.gradle.api.Project.forceCompileSdk36() {
    extensions.findByName("android")?.let { ext ->
        runCatching {
            ext.javaClass
                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(ext, 36)
        }
    }
}

subprojects {
    if (state.executed) forceCompileSdk36() else afterEvaluate { forceCompileSdk36() }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
