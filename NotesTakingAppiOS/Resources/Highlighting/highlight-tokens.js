/*
 * Turns one code block into color ranges with the bundled highlight.js 11.13.0. Both apps ship this file unchanged.
 * Offsets are UTF-16 units of the given code. The code is only ever a value, never part of a script.
 */
var codeTokens = (function () {
    'use strict';

    // Stored language names and the grammar that colors each.
    var GRAMMARS = {
        kotlin: 'kotlin', swift: 'swift', java: 'java', javascript: 'javascript', python: 'python', json: 'json',
        shell: 'bash', typescript: 'typescript', html: 'xml', css: 'css', sql: 'sql', c: 'c', cpp: 'cpp', go: 'go',
        rust: 'rust'
    };

    // Literals, tag names and CSS selectors count as keywords, so markup languages show color.
    var KINDS = {
        keyword: 'keyword', literal: 'keyword', name: 'keyword', 'selector-tag': 'keyword',
        'selector-class': 'keyword', 'selector-id': 'keyword', 'selector-attr': 'keyword',
        'selector-pseudo': 'keyword', string: 'string', regexp: 'string', comment: 'comment'
    };

    function kindOf(scope, inherited) {
        if (!scope) return inherited;
        // Code interpolated into a string is code again.
        if (scope === 'subst') return null;
        if (scope === 'variable.language') return 'keyword';
        var base = scope.split('.')[0];
        return Object.prototype.hasOwnProperty.call(KINDS, base) ? KINDS[base] : inherited;
    }

    function walk(node, kind, start, ranges) {
        if (typeof node === 'string') {
            var end = start + node.length;
            if (kind && end > start) {
                var last = ranges[ranges.length - 1];
                if (last && last[1] === start && last[2] === kind) last[1] = end;
                else ranges.push([start, end, kind]);
            }
            return end;
        }
        var own = kindOf(node.scope, kind);
        return node.children.reduce(function (offset, child) { return walk(child, own, offset, ranges); }, start);
    }

    // The ranges as JSON [[start, end, kind]], or "null" when the code cannot be colored.
    return function (code, language) {
        if (!Object.prototype.hasOwnProperty.call(GRAMMARS, language)) return 'null';
        var result = hljs.highlight(code, { language: GRAMMARS[language], ignoreIllegals: true });
        if (result.errorRaised) return 'null';
        var ranges = [];
        return walk(result._emitter.rootNode, null, 0, ranges) === code.length ? JSON.stringify(ranges) : 'null';
    };
}());

/* For a host that can only pass bytes: the code as little-endian UTF-16. */
function codeTokensFromUtf16(buffer, language) {
    'use strict';
    var units = new Uint16Array(buffer);
    var parts = [];
    for (var index = 0; index < units.length; index += 8192) {
        parts.push(String.fromCharCode.apply(null, units.subarray(index, index + 8192)));
    }
    return codeTokens(parts.join(''), language);
}
