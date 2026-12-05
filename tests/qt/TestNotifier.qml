import QtQuick

QtObject {
    required property string title
    property string icon: ""
    property int primaryCount: 0
    property int secondaryCount: 0
    function activate() { primaryCount++; }
    function secondaryActivate() { secondaryCount++; }
}