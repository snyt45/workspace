import { text } from "node:stream/consumers";
const { createMarkdownExit } = await import(`${process.argv[2]}/dist/index.js`);

process.stdout.write(createMarkdownExit({ html: false }).render(await text(process.stdin)));
