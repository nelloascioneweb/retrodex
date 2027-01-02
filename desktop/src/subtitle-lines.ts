const MARK = '[Retrodex] subs ';

/** Takes the lines for the subtitles out of what a game prints, which comes in pieces. */
export class SubtitleLines {
  private held = '';
  /** The last piece stopped inside a line of the game's. */
  private inside = false;

  constructor(private heard: (what: string, rest: string) => void) {}

  read(piece: string): string {
    const text = this.held + piece;
    const last = text.lastIndexOf('\n') + 1;
    const tail = text.slice(last);
    // Only the start of one of our lines waits for its end: the rest goes on at once.
    const ours = (last > 0 || !this.inside) && (tail.startsWith(MARK) || (!!tail && MARK.startsWith(tail)));
    const first = !this.inside;
    this.inside = !!tail && !ours;
    this.held = ours ? tail : '';
    return (ours ? text.slice(0, last) : text)
      .split(/(?<=\n)/)
      .filter((line, i) => {
        if ((!i && !first) || !line.startsWith(MARK) || !line.endsWith('\n')) return true;
        const [, what, rest] = /^(\S+) ?(.*)/.exec(line.slice(MARK.length).trimEnd()) ?? [];
        if (what) this.heard(what, rest);
        return false;
      })
      .join('');
  }
}
