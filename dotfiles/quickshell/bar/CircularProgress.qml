//
// CircularProgress — a ring gauge with the reading in the middle.
//
//   ╭───────╮
//   │  27%  │      ring: the percentage, and only the percentage
//   ╰───────╯
//    Memory  42°   title, plus an optional chip for a secondary device reading
//   6.2 / 22.8 GB  caption: the absolute quantity behind the percentage
//
// The ring is reserved for one number. An earlier version drew utilisation in
// the ring and put an unrelated quantity (VRAM) in the caption, which made an
// idle GPU look like a bug: an empty ring sitting above a nearly-full figure.
//
import QtQuick
import "."

Item {
    id: ctrl

    property real value: 0             // 0..1 (animated)
    property bool hasValue: true       // false → dash instead of a fake 0%
    property color ringColor: Theme.bar.accent
    property color trackColor: Theme.inkB(0.07)
    property string title: ""
    property string caption: ""
    property string chip: ""           // e.g. a temperature, "42°"
    property color chipColor: Theme.inkB(0.52)
    property real thickness: 8

    implicitWidth: 112
    implicitHeight: 150

    Behavior on value { NumberAnimation { duration: 620; easing.type: Easing.OutCubic } }
    onValueChanged: canvas.requestPaint()
    onRingColorChanged: canvas.requestPaint()
    onHasValueChanged: canvas.requestPaint()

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
            var r = Math.min(width, height) / 2 - ctrl.thickness / 2 - 6
            var start = -Math.PI / 2
            var frac = ctrl.hasValue ? Math.max(0, Math.min(1, ctrl.value)) : 0

            ctx.beginPath()
            ctx.arc(cx, cy, r, 0, 2 * Math.PI)
            ctx.lineWidth = ctrl.thickness
            ctx.strokeStyle = ctrl.trackColor
            ctx.stroke()

            if (frac > 0.002) {
                var c = ctrl.ringColor
                var end = start + 2 * Math.PI * frac

                // A wide, faint pass under the stroke reads as a halo without
                // the banding a Canvas shadow gives at this radius.
                ctx.beginPath()
                ctx.arc(cx, cy, r, start, end)
                ctx.lineWidth = ctrl.thickness + 7
                ctx.lineCap = "round"
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.17)
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy, r, start, end)
                ctx.lineWidth = ctrl.thickness
                ctx.lineCap = "round"
                ctx.strokeStyle = c
                ctx.stroke()
            }
        }

        Text {
            anchors.centerIn: parent
            text: ctrl.hasValue ? Math.round(ctrl.value * 100) + "%" : "—"
            font.family: Theme.font
            font.pixelSize: 23
            font.bold: true
            color: ctrl.hasValue ? Theme.bar.text : Theme.inkB(0.3)
        }
    }

    Row {
        id: titleRow
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: canvas.bottom
        anchors.topMargin: 6
        spacing: 5

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: ctrl.title
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
            color: Theme.inkB(0.94)
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: ctrl.chip !== ""
            width: chipText.implicitWidth + 9
            height: 15
            radius: 4
            color: Theme.inkB(0.07)
            Text {
                id: chipText
                anchors.centerIn: parent
                text: ctrl.chip
                font.family: Theme.font
                font.pixelSize: 9
                font.bold: true
                color: ctrl.chipColor
            }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: titleRow.bottom
        anchors.topMargin: 3
        width: ctrl.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: ctrl.caption
        font.family: Theme.font
        font.pixelSize: 10
        color: Theme.inkB(0.45)
    }
}
