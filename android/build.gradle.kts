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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

subprojects {
    val configureAction = {
        if (plugins.hasPlugin("com.android.library") || plugins.hasPlugin("com.android.application")) {
            val android = extensions.findByName("android")
            if (android != null) {
                try {
                    val getCompileSdk = android.javaClass.getMethod("getCompileSdk")
                    val currentCompileSdk = getCompileSdk.invoke(android) as? Int
                    if (currentCompileSdk == null || currentCompileSdk < 34) {
                        val setCompileSdk = android.javaClass.getMethod("setCompileSdk", Int::class.java)
                        setCompileSdk.invoke(android, 34)
                        logger.lifecycle("Forced compileSdk to 34 for subproject :" + project.name)
                    }
                } catch (e: Exception) {
                    try {
                        val setCompileSdkVersion = android.javaClass.getMethod("setCompileSdkVersion", Int::class.java)
                        setCompileSdkVersion.invoke(android, 34)
                        logger.lifecycle("Forced compileSdkVersion to 34 for subproject :" + project.name)
                    } catch (e2: Exception) {
                        // Ignore
                    }
                }

                try {
                    val getNamespace = android.javaClass.getMethod("getNamespace")
                    val currentNamespace = getNamespace.invoke(android)
                    if (currentNamespace == null) {
                        val setNamespace = android.javaClass.getMethod("setNamespace", String::class.java)
                        val computedNamespace = "com.example." + project.name.replace("-", "_").replace(".", "_")
                        setNamespace.invoke(android, computedNamespace)
                        logger.lifecycle("Set namespace dynamically to " + computedNamespace + " for subproject :" + project.name)
                    }
                } catch (e: Exception) {
                    // Ignore
                }
            }
        }

        val manifestFile = project.file("src/main/AndroidManifest.xml")
        if (manifestFile.exists()) {
            val taskName = "cleanManifestPackage"
            val cleanTask = tasks.register(taskName) {
                doLast {
                    var content = manifestFile.readText()
                    if (content.contains("package=")) {
                        val replaced = content.replace(Regex("""package="[^"]*""""), "")
                        manifestFile.writeText(replaced)
                        logger.lifecycle("Removed package attribute from manifest for " + project.name)
                    }
                }
            }
            tasks.matching { it.name.contains("Manifest") && it.name != taskName }.configureEach {
                dependsOn(cleanTask)
            }
        }
    }

    if (state.executed) {
        configureAction()
    } else {
        afterEvaluate {
            configureAction()
        }
    }
}
