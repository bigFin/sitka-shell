// Foreground on the light Living Glass material, not on separately backed controls.
const lightShelf = Object.freeze({ primary: "#202624", secondary: "#28322d" });

export function exposedInk(rendering, light) {
    return rendering && light ? lightShelf : null;
}
