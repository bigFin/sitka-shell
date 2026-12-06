.pragma library

function label(name) {
    if (name === "SunWorkstation") return qsTr("Sun Ceramic");
    if (name === "RosePine") return qsTr("Rosé Pine");
    return name.replace(/([a-z])([A-Z])/g, "$1 $2");
}

// Sample the same surface and primary inks as the renderer, including the
// four legacy sources which Colours maps into a single mutable M3 palette.
function swatch(name, c) {
    const palette = {SunWorkstation:c.sunWorkstation, SunGraphite:c.sunGraphite,
        LichenSlate:c.lichenSlate, IrisInk:c.irisInk, OsakaJade:c.osakaJade, RoseVellum:c.roseVellum, Observatory:c.observatory}[name];
    if (name === "RoseVellum") return [palette.m3surface, palette.m3surfaceTint];
    if (name === "OsakaJade") return [palette.m3surface, c.jadeInteraction];
    if (palette) return [palette.m3surface, palette.m3primary];
    const source = {EverforestDark:c.everforestDark, EverforestLight:c.everforestLight,
        RosePine:c.rosepine, HighTest:c.highTest}[name];
    return source ? [source.bg, name === "EverforestLight" ? source.pineGreen : source.red] : [];
}
