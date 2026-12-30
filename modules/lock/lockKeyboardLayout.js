.pragma library

function characters(text, shifted = text) {
    return Array.from(text, (ch, index) => ({ text: ch, shifted: shifted[index], units: 1 }));
}

function action(name, units) {
    return { action: name, units };
}

const numberRow = "1234567890";
const backspace = action("backspace", 1.5);
const enter = action("enter", 1.5);
const bottomRow = [
    action("symbols", 1.5), action("clear", 1.5), { text: " ", shifted: " ", units: 4.5 },
    action("hide", 1.5), action("unlock", 2.5)
];

const mainRows = [
    [...characters(numberRow, "!@#$%^&*()"), backspace],
    characters("qwertyuiop", "QWERTYUIOP"),
    [...characters("asdfghjkl", "ASDFGHJKL"), enter],
    [action("shift", 1.5), ...characters("zxcvbnm-.", "ZXCVBNM_,")],
    bottomRow
];

const symbolRows = [
    [...characters(numberRow), backspace],
    characters("!@#$%^&*()"),
    [...characters("`~-_=+[]{}"), enter],
    characters("\\|;:'\",.<>/?"),
    bottomRow
];

const maxUnits = Math.max(...[...mainRows, ...symbolRows].map(row => row.reduce((sum, key) => sum + key.units, 0)));
