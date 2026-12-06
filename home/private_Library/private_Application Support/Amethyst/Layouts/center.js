// Center layout for Amethyst, layout key "center": Rectangle Pro's Almost
// Maximize, kept at full height. Amethyst finds it by its file name in
// ~/Library/Application Support/Amethyst/Layouts/ when it starts.
//
// Every window gets the same frame: full height, centred horizontally at WIDTH_SCALE
// of the screen but no wider than MAX_WIDTH points, stacked like fullscreen; the
// focused window sits on top. 1.0 on both scales, with no cap, = fullscreen.
//
// MAX_WIDTH sizes the browser for a 1440-point page, the desktop width most sites
// are designed at: wide enough for Bootstrap's largest container (1320, from a
// 1400-point viewport) and still short of Tailwind's 2xl step at 1536, past which
// pages stretch to the edges. Zen keeps its tabs in a 230-point sidebar on the
// left with an 8-point margin round the page, so the window is 1440 + 238, rounded.
const WIDTH_SCALE = 0.9;
const MAX_WIDTH = 1680;
const HEIGHT_SCALE = 1.0;

function layout() {
    return {
        name: "Center",
        getFrameAssignments: (windows, screenFrame) => {
            const width = Math.min(MAX_WIDTH, Math.round(screenFrame.width * WIDTH_SCALE));
            const height = Math.round(screenFrame.height * HEIGHT_SCALE);
            const frame = {
                x: Math.round(screenFrame.x + (screenFrame.width - width) / 2),
                y: Math.round(screenFrame.y + (screenFrame.height - height) / 2),
                width: width,
                height: height
            };
            return windows.reduce((frames, w) => ({ ...frames, [w.id]: frame }), {});
        }
    };
}
