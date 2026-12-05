// Center layout for Amethyst, layout key "center": Rectangle Pro's Almost
// Maximize, kept at full height. Amethyst finds it by its file name in
// ~/Library/Application Support/Amethyst/Layouts/ when it starts.
//
// Every window gets the same frame: full height, centred horizontally at WIDTH_SCALE
// of the screen but no wider than MAX_WIDTH points, stacked like fullscreen; the
// focused window sits on top. 1.0 on both scales, with no cap, = fullscreen.
//
// MAX_WIDTH keeps web pages from stretching on a wide display: most sites stop
// their content at 1200 to 1320 points (Bootstrap's widest container is 1320, from
// a 1400-point viewport), so 1440 fits that with a margin and leaves no wide gutters.
const WIDTH_SCALE = 0.9;
const MAX_WIDTH = 1440;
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
