"use strict";

// Keep parser locations, SourceCode and the directive scanner on the same
// UTF-16 offsets. A CRLF is one line break, including after a hashbang.
const LINE_BREAK = /\r\n|[\n\r\u2028\u2029]/u;

function splitSourceLines(text) {
  return text.split(LINE_BREAK);
}

function sourceLineStartIndices(text) {
  const indices = [0];
  const breaks = new RegExp(LINE_BREAK, "gu");
  while (breaks.test(text)) indices.push(breaks.lastIndex);
  return indices;
}

function sourceLocFromIndex(lineStarts, index) {
  let low = 0;
  let high = lineStarts.length - 1;
  while (low < high) {
    const middle = Math.floor((low + high + 1) / 2);
    if (lineStarts[middle] <= index) {
      low = middle;
    } else {
      high = middle - 1;
    }
  }
  return { line: low + 1, column: index - lineStarts[low] };
}

function skipLineComment(text, index, limit) {
  while (index < limit) {
    const code = text.charCodeAt(index);
    if (code === 0x0a || code === 0x0d || code === 0x2028 || code === 0x2029) break;
    index += 1;
  }
  return index;
}

// The compatibility pass needs only the first code offset and the next line
// of code after each utlint directive. Comments arrive in source order.
function directiveLocations(text, comments, lineStarts) {
  function nextCode(offset, index) {
    while (offset < text.length) {
      if (/\s/u.test(text[offset])) {
        offset += 1;
      } else if (comments[index]?.range[0] === offset) {
        offset = comments[index++].range[1];
      } else {
        break;
      }
    }
    return offset;
  }

  const start = text.startsWith("#!") ? skipLineComment(text, 2, text.length) : 0;
  const first = nextCode(start, 0);
  let next = first;
  return (comment, index) => {
    // Consecutive directives share the same next code offset.
    if (next < comment.range[1]) next = nextCode(comment.range[1], index + 1);
    return {
      topLevel: comment.range[0] < first,
      nextCodeLine: next < text.length ? sourceLocFromIndex(lineStarts, next).line : null
    };
  };
}

module.exports = { sourceLineStartIndices, sourceLocFromIndex, splitSourceLines, skipLineComment, directiveLocations };
