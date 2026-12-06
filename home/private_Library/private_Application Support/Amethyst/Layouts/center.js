// Center layout for Amethyst, layout key "center": Rectangle Pro's Almost
// Maximize, kept at full height. Amethyst finds it by its file name in
// ~/Library/Application Support/Amethyst/Layouts/ when it starts.
//
// Every window gets the same frame: full height, centred horizontally at WIDTH_SCALE
// of the screen but no wider than MAX_WIDTH points, stacked like fullscreen; the
// focused window sits on top. 1.0 on both scales, with no cap, = fullscreen.
//
// MAX_WIDTH sizes the browser for a page 1440 points wide, the desktop width
// most sites are designed at: past Bootstrap's 1400 breakpoint, where its widest
// container starts, and short of Tailwind's 2xl at 1536. Zen keeps its tabs in a
// 230-point sidebar on the left and an 8-point margin on the page's right, and
// Amethyst's window margin takes 4 points off each side: 1440 + 230 + 8 + 8.
const WIDTH_SCALE = 0.9;
const MAX_WIDTH = 1686;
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
