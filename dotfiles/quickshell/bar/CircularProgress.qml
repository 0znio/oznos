//
// CircularProgress — an animated ring gauge (Canvas-based) with a glowing,
// gradient stroke, big center read-out, a title and a caption.
//
import QtQuick
import "."

Item {
    id: ctrl

    property real value: 0           // 0..1 (animated)
    property color ringColor: Theme.accent
    property color trackColor: Qt.rgba(1, 1, 1, 0.08)
    property string icon: ""
    property string title: ""
    property string caption: ""
    property real thickness: 9

    implicitWidth: 110
    implicitHeight: 150

    Behavior on value { NumberAnimation { duration: 650; easing.type: Easing.OutCubic } }
    onValueChanged: canvas.requestPaint()
    onRingColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        width: ctrl.width
        height: ctrl.width
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        renderStrategy: Canvas.Cooperative

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var cx = width / 2, cy = height / 2
            var r = Math.min(width, height) / 2 - ctrl.thickness / 2 - 4
            var start = -Math.PI / 2

            // track
            ctx.beginPath()
            ctx.arc(cx, cy, r, 0, 2 * Math.PI)
            ctx.lineWidth = ctrl.thickness
            ctx.strokeStyle = ctrl.trackColor
            ctx.stroke()

            // value arc — clean flat stroke, rounded cap
            if (ctrl.value > 0.001) {
                ctx.beginPath()
                ctx.arc(cx, cy, r, start, start + 2 * Math.PI * Math.min(ctrl.value, 1))
                ctx.lineWidth = ctrl.thickness
                ctx.lineCap = "round"
                ctx.strokeStyle = ctrl.ringColor
                ctx.stroke()
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: -1
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ctrl.icon
                font.family: Theme.iconFont
                font.pixelSize: 16
                color: ctrl.ringColor
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: (ctrl.value * 100).toFixed(1) + "%"
                font.family: Theme.font
                font.pixelSize: 20
                font.bold: true
                color: "white"
            }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: canvas.bottom
        anchors.topMargin: 7
        spacing: 1
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ctrl.title
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
            color: Qt.rgba(1, 1, 1, 0.92)
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: ctrl.caption
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.font
            font.pixelSize: 10
            color: Qt.rgba(1, 1, 1, 0.45)
        }
    }
}
