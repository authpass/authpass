if (System.getProperty("design.codeux.ndkVersion") == null) {
//    println("Setting ndkVersion")
    if (rootProject.hasProperty("design.codeux.ndkVersion")) {
        System.setProperty("design.codeux.ndkVersion", rootProject.property("design.codeux.ndkVersion").toString())
    } else {
        System.setProperty("design.codeux.ndkVersion", "25.1.8937393")
    }
}
println("ndkVersion: ${System.getProperty("design.codeux.ndkVersion")}")

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.layout.buildDirectory.set(File("../build"))
subprojects {
    project.layout.buildDirectory.set(rootProject.layout.buildDirectory.get().dir(project.name))
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory.get())
}
