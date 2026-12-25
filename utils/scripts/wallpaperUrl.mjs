// Wallpaper paths are filesystem names, not pre-escaped URL components.
export function wallpaperUrl(path) {
    if (!path) return "";
    if (!path.startsWith("/")) return path;
    return "file://" + path.split("/").map(part => encodeURIComponent(part)).join("/");
}
