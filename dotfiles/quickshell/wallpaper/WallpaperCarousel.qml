//
// WallpaperCarousel
// -----------------
// The horizontal coverflow strip used by shell.qml. It owns the folder model
// and the ListView, and exposes a small surface to the parent:
//
//   properties in : accent, uiFont, wallpaperDir, search, currentPath
//   properties out: count, currentName, listView (the ListView)
//   methods        : applyCurrent(), preselectCurrent(), moveBy(delta)
//   signal         : apply(path)  -> emitted when a wallpaper is chosen
//

import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Qt.labs.folderlistmodel

Item {
    id: carousel

    // ---- Inputs from shell.qml ----
    property color accent: "#4db8ff"
    property string uiFont: "JetBrainsMono Nerd Font"
    property string wallpaperDir: ""
    property string search: ""
    property string currentPath: ""

    // ---- Outputs ----
    property alias listView: listView
    property int count: folderModel.count
    property string currentName: {
        if (folderModel.count <= 0) return ""
        var i = Math.max(0, Math.min(listView.currentIndex, folderModel.count - 1))
        var n = folderModel.get(i, "fileBaseName")
        return n ? n : ""
    }

    signal apply(string path)

    // ---- Card geometry (16:9) ----
    readonly property real cardH: Math.max(120, height * 0.82)
    readonly property real cardW: cardH * 16 / 9
    readonly property real cardSpacing: Math.round(-cardW * 0.08)  // slight coverflow overlap

    function moveBy(delta) {
        if (folderModel.count <= 0) return
        var i = listView.currentIndex + delta
        listView.currentIndex = Math.max(0, Math.min(i, folderModel.count - 1))
    }

    function applyCurrent() {
        if (folderModel.count <= 0) return
        var i = Math.max(0, Math.min(listView.currentIndex, folderModel.count - 1))
        var p = folderModel.get(i, "filePath")
        if (p) carousel.apply(p)
    }

    // Preselect is requested when the picker opens, but the folder model may
    // still be loading at that moment (it loads asynchronously). So we set a
    // pending flag and retry whenever the model gains data, until it resolves.
    property bool pendingPreselect: false

    function preselectCurrent() {
        pendingPreselect = true
        tryPreselect()
    }

    function tryPreselect() {
        if (!pendingPreselect) return
        if (!carousel.currentPath) return
        if (folderModel.status !== FolderListModel.Ready || folderModel.count <= 0) return
        for (var i = 0; i < folderModel.count; i++) {
            if (folderModel.get(i, "filePath") === carousel.currentPath) {
                listView.currentIndex = i
                listView.positionViewAtIndex(i, ListView.Center)
                pendingPreselect = false
                return
            }
        }
        pendingPreselect = false   // current wallpaper isn't in this folder; give up quietly
    }

    onCurrentPathChanged: tryPreselect()
    // Once the user starts searching, stop trying to jump back to the current one.
    onSearchChanged: if (search.length > 0) pendingPreselect = false

    // ---- The wallpaper list (filtering reuses FolderListModel itself) ----
    readonly property var exts: ["jpg", "jpeg", "png", "webp"]
    FolderListModel {
        id: folderModel
        folder: "file://" + carousel.wallpaperDir
        showDirs: false
        sortField: FolderListModel.Name
        caseSensitive: false
        nameFilters: {
            var q = carousel.search.toLowerCase()
            var base = q.length ? "*" + q + "*" : "*"
            return carousel.exts.map(function (e) { return base + "." + e })
        }
        onStatusChanged: if (status === FolderListModel.Ready) carousel.tryPreselect()
        onCountChanged: carousel.tryPreselect()
    }

    ListView {
        id: listView
        anchors.fill: parent

        orientation: ListView.Horizontal
        model: folderModel
        spacing: carousel.cardSpacing
        cacheBuffer: 4000                       // keep neighbours warm for smooth scroll
        clip: false

        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: width / 2 - carousel.cardW / 2
        preferredHighlightEnd: width / 2 - carousel.cardW / 2
        highlightMoveDuration: 260
        boundsBehavior: Flickable.StopAtBounds

        // Mouse-wheel / touchpad scroll steps one card at a time.
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (e) {
                var d = (e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x)
                carousel.moveBy(d < 0 ? 1 : -1)
            }
        }

        delegate: Item {
            id: cell
            required property int index
            required property string filePath
            required property url fileUrl

            width: carousel.cardW
            height: listView.height

            // Distance of this card's centre from the viewport centre, 0..1.
            readonly property real centreX: x + width / 2 - listView.contentX
            readonly property real dist: Math.abs(centreX - listView.width / 2)
            readonly property real n: Math.min(dist / (carousel.cardW * 1.15), 1.0)
            readonly property bool isCentred: n < 0.10

            z: Math.round((1 - n) * 100)

            Item {
                id: card
                anchors.centerIn: parent
                width: carousel.cardW
                height: carousel.cardH

                // Coverflow depth: centre card full size, neighbours shrink/fade.
                scale: 1.0 - 0.20 * cell.n
                opacity: 1.0 - 0.55 * cell.n
                transformOrigin: Item.Center

                // Soft shadow under the card (stronger for the centred one).
                RectangularShadow {
                    anchors.fill: frame
                    radius: frame.radius
                    blur: 34
                    spread: 2
                    offset.y: 10
                    color: Qt.rgba(0, 0, 0, 0.55)
                    opacity: 1.0 - cell.n
                }

                Rectangle {
                    id: frame
                    anchors.fill: parent
                    radius: 16
                    color: "#15161a"
                    clip: true

                    Image {
                        id: img
                        anchors.fill: parent
                        source: cell.fileUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 640
                        sourceSize.height: 360
                        visible: false
                    }
                    // Round the image corners to match the frame.
                    OpacityMask {
                        anchors.fill: img
                        source: img
                        maskSource: Rectangle {
                            width: img.width
                            height: img.height
                            radius: frame.radius
                        }
                    }

                    // Loading shimmer until the image is ready.
                    Rectangle {
                        anchors.fill: parent
                        visible: img.status !== Image.Ready
                        color: "#1d1f25"
                        Text {
                            anchors.centerIn: parent
                            text: ""
                            font.family: carousel.uiFont
                            font.pixelSize: 26
                            color: Qt.rgba(1, 1, 1, 0.25)
                        }
                    }
                }

                // Accent border + subtle glow on the centred card.
                Rectangle {
                    anchors.fill: frame
                    radius: frame.radius
                    color: "transparent"
                    border.width: cell.isCentred ? 3 : 0
                    border.color: carousel.accent
                    Behavior on border.width { NumberAnimation { duration: 120 } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (listView.currentIndex === cell.index) carousel.applyCurrent()
                        else listView.currentIndex = cell.index
                    }
                    onDoubleClicked: {
                        listView.currentIndex = cell.index
                        carousel.applyCurrent()
                    }
                }
            }
        }
    }

    // Friendly empty-state.
    Text {
        anchors.centerIn: parent
        visible: folderModel.count === 0
        text: carousel.search.length > 0
              ? "No wallpapers match \"" + carousel.search + "\""
              : "No wallpapers found in " + carousel.wallpaperDir
        font.family: carousel.uiFont
        font.pixelSize: 15
        color: Qt.rgba(1, 1, 1, 0.5)
    }
}
