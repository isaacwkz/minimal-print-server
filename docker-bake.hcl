variable "HOME" {
    default = "/tmp"
}

variable "CACHE" {
    default = "${HOME}/tmp"
}

variable "DEST" {
    default = "./"
}

variable "APP_VERSION" {
    default = ""
}

group "default" {
    targets = [
        "server",
        "print-cli",
    ]
}

target "server" {
    dockerfile = "docker/Dockerfile.server"
    args = {
        APP_VERSION = "${APP_VERSION}"
    }
    cache-from = ["type=local,src=${CACHE}/server-cache"]
    cache-to   = ["type=local,mode=max,dest=${CACHE}/server-cache"]
    output     = ["${DEST}/"]
}

target "print-cli" {
    dockerfile = "docker/Dockerfile.print-cli"
    args = {
        APP_VERSION = "${APP_VERSION}"
    }
    cache-from = ["type=local,src=${CACHE}/print-cli-cache"]
    cache-to   = ["type=local,mode=max,dest=${CACHE}/print-cli-cache"]
    output     = ["${DEST}/"]
}

target "guten-print" {
    dockerfile = "docker/Dockerfile.guten-print"
    cache-from = ["type=local,src=${CACHE}/guten-print-cache"]
    cache-to   = ["type=local,mode=max,dest=${CACHE}/guten-print-cache"]
    output     = ["${DEST}/bin/lib"]
}

target "utest" {
    dockerfile = "docker/Dockerfile.utest"
    cache-from = ["type=local,src=${CACHE}/utest-cache"]
    cache-to   = ["type=local,mode=max,dest=${CACHE}/utest-cache"]
    output     = ["type=cacheonly"]
}