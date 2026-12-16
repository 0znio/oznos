//
// WavyProgress — the Android 14 / Material 3 media progress line.
//
// The elapsed portion is drawn as a travelling sine wave, the remainder as a
// flat track, with a small gap between the two so the boundary reads as a
// position marker without needing a separate thumb.
//
// Two behaviours matter for it to feel right rather than gimmicky:
//   * the wave SCROLLS while playing (phase advances), so motion communicates
//     "this is running" even when the position barely moves;
//   * the amplitude eases to zero when paused, so it settles into a plain line
//     instead of freezing mid-squiggle.
//
// Painting is driven by Canvas rather than QtQuick.Shapes because the path is
// regenerated every frame; a Shape would rebuild its geometry node each time
// for no benefit at this size.
//
import QtQuick

Item {
    id: root

    property real  progress: 0                              // 0..1
    property color activeColor: Theme.panel.text
    property color trackColor: Theme.inkP(0.10)
    property bool  playing: true

    property real amplitude: 3                              // peak, px
    property real wavelength: 20                            // px per cycle
    property real lineWidth: 3
    property real gap: 6                                    // px between wave and track

    implicitHeight: Math.max(lineWidth, amplitude * 2 + lineWidth) + 2

    // Live amplitude: eases to 0 on pause so the line relaxes flat.
    property real _amp: playing ? amplitude : 0
    Behavior on _amp { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    property real _phase: 0
    NumberAnimation on _phase {
        // Only burn frames when the sidebar is actually on screen AND playing.
        running: root.visible && root.playing
        loops: Animation.Infinite
        from: 0; to: 2 * Math.PI
        duration: 1600
    }

    onProgressChanged: cv.requestPaint()
    on_PhaseChanged:   cv.requestPaint()
    on_AmpChanged:     cv.requestPaint()
    onWidthChanged:    cv.requestPaint()
    onActiveColorChanged: cv.requestPaint()

    Canvas {
        id: cv
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()

            const w = width, mid = height / 2
            const x = Math.max(0, Math.min(1, root.progress)) * w
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.lineWidth = root.lineWidth

            // Remaining track — flat, starting after the gap.
            const trackStart = Math.min(x + root.gap, w)
            if (trackStart < w) {
                ctx.beginPath()
                ctx.strokeStyle = root.trackColor
                ctx.moveTo(trackStart, mid)
                ctx.lineTo(w, mid)
                ctx.stroke()
            }

            // Elapsed — travelling sine. Stepped at 2px: at this width the extra
            // vertices are invisible but halve the per-frame path cost.
            if (x > 0.5) {
                ctx.beginPath()
                ctx.strokeStyle = root.activeColor
                const k = 2 * Math.PI / Math.max(1, root.wavelength)
                for (let px = 0; px <= x; px += 2) {
                    const y = mid + root._amp * Math.sin(k * px - root._phase)
                    px === 0 ? ctx.moveTo(px, y) : ctx.lineTo(px, y)
                }
                // always finish exactly on the play head
                ctx.lineTo(x, mid + root._amp * Math.sin(k * x - root._phase))
                ctx.stroke()
            }
        }
    }
}
