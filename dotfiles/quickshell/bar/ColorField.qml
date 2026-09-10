//
// ColorField — a labelled colour row for the Settings app: a live swatch, an
// editable #RRGGBB hex field, and a strip of quick-pick preset swatches. Emits
// `edited(hex)` whenever a valid colour is chosen (typed or picked).
//
import QtQuick
import QtQuick.Controls
import "."

Item {
    id: cf

    property string label: ""
    property string value: "#ffffff"          // current colour (hex string)
    signal edited(string hex)

    readonly property var presets: [
        "#f02132", "#ff6b5e", "#e6a14b", "#e6c547", "#3cd878", "#39da7c",
        "#21d4c4", "#4db8ff", "#74b3ed", "#4d9fff", "#b76ff1", "#e35b5b",
        "#1c1c1c", "#d4d4d4", "#ffffff", "#04272f"
    ]

    function normalize(s) {
        s = (s || "").trim()
        if (s[0] !== "#") s = "#" + s
        return /^#[0-9a-fA-F]{6}$/.test(s) ? s.toLowerCase() : ""
    }
    function commit(s) {
        var n = normalize(s)
        if (n && n !== cf.value) cf.edited(n)
    }

    implicitHeight: 40
    width: parent ? parent.width : 360

    // label
    Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 150
        text: cf.label
        elide: Text.ElideRight
        font.family: Theme.font; font.pixelSize: 13
        color: Qt.rgba(1, 1, 1, 0.82)
    }

    // swatch + hex field
    Row {
        id: editRow
        anchors.left: parent.left
        anchors.leftMargin: 158
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Rectangle {
            width: 26; height: 26; radius: 7
            color: cf.value
            border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.2)
            anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle {
            width: 96; height: 28; radius: 8
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: hexField.activeFocus ? Theme.accent : Qt.rgba(1, 1, 1, 0.1)
            TextField {
                id: hexField
                anchors.fill: parent
                anchors.leftMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                text: cf.value
                color: cf.normalize(text) ? "white" : "#ff6b6b"
                font.family: Theme.font; font.pixelSize: 12
                background: null
                selectByMouse: true
                onEditingFinished: cf.commit(text)
                onAccepted: cf.commit(text)
                // re-sync when the external value changes and we're not editing
                Connections {
                    target: cf
                    function onValueChanged() { if (!hexField.activeFocus) hexField.text = cf.value }
                }
            }
        }
    }

    // preset swatches
    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Repeater {
            model: cf.presets
            Rectangle {
                width: 16; height: 16; radius: 4
                color: modelData
                border.width: cf.value.toLowerCase() === modelData.toLowerCase() ? 2 : 1
                border.color: cf.value.toLowerCase() === modelData.toLowerCase()
                              ? "white" : Qt.rgba(1, 1, 1, 0.18)
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cf.edited(modelData)
                }
            }
        }
    }
}
