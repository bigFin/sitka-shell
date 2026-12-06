import Quickshell.Io
import QtQuick

JsonObject {
    property string weatherLocation: "" // A lat,long pair or empty for autodetection, e.g. "37.8267,-122.4233"
    property bool useFahrenheit: [Locale.ImperialUSSystem, Locale.ImperialSystem].includes(Qt.locale().measurementSystem)
    property bool useTwelveHourClock: Qt.locale().timeFormat(Locale.ShortFormat).toLowerCase().includes("a")
    property string gpuType: ""
    property int visualiserBars: 45
    property real audioIncrement: 0.1
    property string defaultPlayer: "Spotify"
    property list<var> playerAliases: [
        {
            "from": "com.github.th_ch.youtube_music",
            "to": "YT Music"
        }
    ]

    property AgentUsage agentUsage: AgentUsage {}

    property Papertoy papertoy: Papertoy {}

    component Papertoy: JsonObject {
        property string shaderPath: ""      // Path to .glsl shader file
        property list<string> args: []      // Additional arguments for papertoy
    }

    component AgentUsage: JsonObject {
        property bool showCodex: true
        property bool showAdditionalCodexLimits: false
        property bool showClaude: false
        property bool showAntigravityStatusLine: false
        property bool pollAntigravity: false
    }
}
