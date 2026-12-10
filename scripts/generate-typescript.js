#!/usr/bin/env node

/**
 * TypeScript Definition Generator for Hammerspoon 2
 *
 * Generates a hammerspoon.d.ts file from the extracted JSON documentation
 * This allows users to write their Hammerspoon configuration in TypeScript
 * with full autocomplete, type checking, and inline documentation.
 */

const fs = require('fs');
const path = require('path');
const { THROWS_DESCRIPTION } = require('./docs-strings');
const { typeWithFieldDocs, memberKey } = require('./docs-params');

const JSON_DIR = path.join(__dirname, '..', 'docs', 'json');
const OUTPUT_FILE = path.join(__dirname, '..', 'docs', 'hammerspoon.d.ts');

// Names that are fine as JS properties (`hs.appinfo.arguments`, `obj.new()`) but can't be
// declared as `function <name>` or `const <name>` inside a namespace: reserved words, the
// words strict mode reserves, and `arguments`/`eval`, which strict mode forbids as declared
// names (TypeScript 7 rejects `const arguments` in any .d.ts with TS1100).
const NAMES_NOT_DECLARABLE_IN_NAMESPACE = new Set([
    'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', 'default', 'delete',
    'do', 'else', 'enum', 'export', 'extends', 'false', 'finally', 'for', 'function', 'if',
    'import', 'in', 'instanceof', 'new', 'null', 'return', 'super', 'switch', 'this', 'throw',
    'true', 'try', 'typeof', 'var', 'void', 'while', 'with',
    'implements', 'interface', 'let', 'package', 'private', 'protected', 'public', 'static',
    'yield', 'arguments', 'eval',
]);

/**
 * The types of a Spoon, for hs.spoons. A Spoon is whatever its init.js exports, so there's no
 * Swift type to document: instead, a Spoon that ships an init.d.ts (as Spoons made from the
 * Spoons2Template repository do) adds itself to the HSSpoons interface with `declare global`,
 * and hs.spoons.load() and use() return the Spoon they're given the name of.
 */
const SPOON_DECLARATIONS = `/**
 * What every loaded Spoon has: the details \`hs.spoons.load()\` sets on it from its \`spoon.json\`.
 */
interface HSSpoon {
    /** The Spoon's name */
    readonly name: string;
    /** Who wrote the Spoon */
    readonly author: string;
    /** The Spoon's version */
    readonly version: string;
    /** What the Spoon does */
    readonly description: string;
}

/**
 * A hotkey for one of a Spoon's actions, as \`[mods, key, message]\` or \`{ mods, key, message }\`.
 * \`message\` is optional: a string is shown when the hotkey is pressed, and \`true\` shows the
 * action's own message.
 */
type HSSpoonHotkey = [mods: string[], key: string | number, message?: string | boolean] | { mods: string[]; key: string | number; message?: string | boolean };

/**
 * The methods \`hs.spoons.load()\` gives a Spoon that exports \`bindings\`, whose actions are \`Action\`.
 */
interface HSSpoonHotkeyMethods<Action extends string> {
    /**
     * Binds hotkeys to the Spoon's actions. A hotkey of \`null\` or \`false\` unbinds the action's hotkey.
     * @param mapping The hotkey for each action, keyed by the action's name
     * @returns The Spoon, so calls can be chained
     */
    bindHotkeys(mapping: { [A in Action]?: HSSpoonHotkey | null | false }): this;

    /**
     * Unbinds the hotkeys of some or all of the Spoon's actions.
     * @param actions The actions whose hotkeys to unbind, or all of them if it's left out
     * @returns The Spoon, so calls can be chained
     */
    unbindHotkeys(actions?: Action[]): this;
}

/**
 * The Spoon whose init.js exports \`Exports\`, once \`hs.spoons.load()\` has loaded it. A Spoon's
 * init.d.ts registers itself as \`HSSpoons[name]: HSSpoonOf<typeof its exports>\`.
 */
type HSSpoonOf<Exports> = HSSpoon & (Exports extends { bindings: infer Bindings }
    ? Omit<Exports, keyof HSSpoon | "bindHotkeys" | "unbindHotkeys"> & HSSpoonHotkeyMethods<Extract<keyof Bindings, string>>
    : Omit<Exports, keyof HSSpoon>);

/**
 * The Spoons that ship type declarations, keyed by name. Each Spoon's init.d.ts adds itself, with
 * \`declare global { interface HSSpoons { Name: HSSpoonOf<...> } }\`, so including \`Spoons/*\\/init.d.ts\`
 * in your tsconfig.json types \`hs.spoons.load("Name")\`, \`hs.spoons.use("Name", ...)\` and
 * \`hs.spoons.Name\`.
 */
interface HSSpoons {}

/**
 * A Spoon that doesn't ship type declarations: its details, and anything else.
 */
type HSUntypedSpoon = HSSpoon & { [property: string]: any };

/**
 * The Spoon named \`Name\`: its declared type if it ships one, or else \`HSUntypedSpoon\`.
 */
type HSSpoonNamed<Name extends string> = Name extends keyof HSSpoons ? HSSpoons[Name] : HSUntypedSpoon;

/**
 * The settings \`hs.spoons.use()\`'s \`config\` can set on the Spoon named \`Name\`: the properties it
 * exports that aren't methods.
 */
type HSSpoonConfig<Name extends string> = Name extends keyof HSSpoons
    ? { [K in keyof HSSpoons[Name] as K extends keyof HSSpoon ? never : HSSpoons[Name][K] extends (...args: any[]) => any ? never : K]?: HSSpoons[Name][K] }
    : Record<string, any>;

/**
 * The hotkeys \`hs.spoons.use()\`'s \`hotkeys\` can bind for the Spoon named \`Name\`: what its
 * \`bindHotkeys()\` takes.
 */
type HSSpoonHotkeys<Name extends string> = Name extends keyof HSSpoons
    ? (HSSpoons[Name] extends { bindHotkeys(mapping: infer Mapping): any } ? Mapping : Record<string, any>)
    : Record<string, any>;

`;

/**
 * TypeScript-only additions to modules whose types their doc comments can't express:
 * `declarations` go before the module, and each of `methods` can have `typeParameters`, and
 * replace the types of parameters (`params`), of an object parameter's fields (`fields`), and of
 * what it returns (`returns`).
 */
const MODULE_TYPESCRIPT_EXTRAS = {
    'hs.spoons': {
        declarations: SPOON_DECLARATIONS,
        methods: {
            load: {
                typeParameters: 'Name extends string',
                params: { name: 'Name' },
                returns: 'HSSpoonNamed<Name>',
            },
            use: {
                typeParameters: 'Name extends string',
                params: { name: 'Name' },
                fields: {
                    options: {
                        config: 'HSSpoonConfig<Name>',
                        hotkeys: 'HSSpoonHotkeys<Name> | "default"',
                        fn: '(spoon: HSSpoonNamed<Name>) => void',
                    },
                },
                returns: 'Promise<HSSpoonNamed<Name> | null>',
            },
        },
    },
};

/**
 * A module's method with its TypeScript-only extras (see MODULE_TYPESCRIPT_EXTRAS) applied: its
 * replaced parameter and field types become `tsType`s, which win over the Swift-derived types.
 */
function methodWithExtras(method, extras) {
    if (!extras) return method;
    return {
        ...method,
        params: (method.params || []).map(p => {
            const fields = extras.fields?.[p.name];
            return {
                ...p,
                tsType: extras.params?.[p.name] ?? p.tsType,
                fields: fields && p.fields ? p.fields.map(f => ({ ...f, tsType: fields[f.name] ?? f.tsType })) : p.fields,
            };
        }),
    };
}

/**
 * Whether every member of a module can be declared in a `declare namespace` block. A module
 * with a member that can't be is declared as an interface instead, whose members can have any
 * name.
 */
function moduleFitsNamespace(moduleData) {
    return [...(moduleData.methods || []), ...(moduleData.properties || [])]
        .every(member => !NAMES_NOT_DECLARABLE_IN_NAMESPACE.has(member.name));
}

/**
 * The name of the interface a module that doesn't fit a namespace is declared as, e.g.
 * `HSAppinfoModule` for `hs.appinfo`.
 */
function moduleInterfaceName(moduleName) {
    const words = moduleName.split('.').filter(word => word !== 'hs');
    return `HS${words.map(word => word.charAt(0).toUpperCase() + word.slice(1)).join('')}Module`;
}

/**
 * Find the index of the first colon at bracket-depth 0 within a string.
 * Returns -1 if no such colon exists (i.e. the string is an array type, not a dictionary).
 */
function findTopLevelColon(s) {
    let depth = 0;
    for (let i = 0; i < s.length; i++) {
        if (s[i] === '[') depth++;
        else if (s[i] === ']') depth--;
        else if (s[i] === ':' && depth === 0) return i;
    }
    return -1;
}

/**
 * Convert Swift type to TypeScript type.
 * Uses bracket-counting rather than regex so nested types like [[String: Any]] resolve correctly.
 * @param {string} swiftType - The Swift type to convert
 * @param {string|null} promiseType - If this is a JSPromise, the inner type from documentation
 */
function swiftTypeToTS(swiftType, promiseType = null) {
    if (!swiftType) return 'any';

    const s = swiftType.trim();

    const typeMap = {
        'String': 'string',
        'Int': 'number',
        'Double': 'number',
        'Float': 'number',
        'Bool': 'boolean',
        'TimeInterval': 'number',
        'UInt32': 'number',
        'Int32': 'number',
        'Int64': 'number',
        'UInt16': 'number',
        'UInt64': 'number',
        'NSNumber': 'number',
        'NSDate': 'Date',
        'Date': 'Date',
        'Any': 'any',
        'Void': 'void',
        // A JSValue param/return that isn't a JSFunction/JSPromise is a deliberately
        // dynamic value (e.g. a canvas element attribute, which can be a string, number,
        // boolean, nested object, or array) -- there is no single concrete Swift type to
        // map it to, so it surfaces as `any` in TypeScript too.
        'JSValue': 'any'
    };

    // Handle JSFunction - convert to a callable type.
    // JSFunction? must be handled before the generic ?-stripper to fix precedence:
    // "(...args: any[]) => any | null" would be parsed by TS as a function returning
    // "any | null" rather than an optional function. We parenthesise to fix that.
    if (s === 'JSFunction?' || s === 'JSFunction') {
        const fnType = '(...args: any[]) => any';
        return s.endsWith('?') ? `(${fnType}) | null` : fnType;
    }

    // Handle JSPromise - convert to Promise<T>
    // JSPromise? -> Promise<T> (the ? is expected since promises can fail to create)
    if (s === 'JSPromise?' || s === 'JSPromise') {
        const innerType = promiseType ? swiftTypeToTS(promiseType) : 'any';
        return `Promise<${innerType}>`;
    }

    // Handle optionals — strip trailing ? and recurse.
    // Swift nil bridges to JS null (not undefined), so all optional types use | null.
    if (s.endsWith('?')) {
        return `${swiftTypeToTS(s.slice(0, -1))} | null`;
    }

    // Handle [T] arrays and [K: V] dictionaries.
    // Regex alone can't distinguish these when T is itself a dictionary (e.g. [[String: Any]]),
    // so we use bracket-counting to find the key/value split at depth 0.
    if (s.startsWith('[') && s.endsWith(']')) {
        const inner = s.slice(1, -1).trim();
        const colonPos = findTopLevelColon(inner);
        if (colonPos !== -1) {
            const key = inner.slice(0, colonPos).trim();
            const value = inner.slice(colonPos + 1).trim();
            return `Record<${swiftTypeToTS(key)}, ${swiftTypeToTS(value)}>`;
        }
        return `${swiftTypeToTS(inner)}[]`;
    }

    return typeMap[s] || s;
}

/**
 * Resolve the TypeScript type for a parameter.
 * A {TypeScript type} annotation in the doc comment overrides the Swift-derived type.
 */
function resolveParamType(p, fromSwift = true) {
    if (p.tsType) return p.tsType;
    return fromSwift ? swiftTypeToTS(p.type) : p.type;
}

/**
 * A parameter as declared in a signature. The fields of an object it takes are listed one per
 * line under their descriptions, so editors show those too. indent is the declaration's own.
 */
function paramDeclaration(p, indent, fromSwift = true) {
    const prefix = p.rest ? '...' : '';
    const type = typeWithFieldDocs(resolveParamType(p, fromSwift), p.fields, indent, escapeDocComment);
    return `${prefix}${p.name}${p.optional ? '?' : ''}: ${type}`;
}

/**
 * A return type as declared in a signature, with the fields of the object it's about documented
 * as for paramDeclaration().
 */
function returnDeclaration(returns, type, indent) {
    return typeWithFieldDocs(type, returns.fields, indent, escapeDocComment);
}

/**
 * Extract property type from Swift signature
 */
function extractPropertyType(signature) {
    const typeMatch = signature.match(/var\s+\w+\s*:\s*([^{]+)/);
    return typeMatch ? typeMatch[1].trim() : 'any';
}

/**
 * Returns true if the Swift property signature declares both get and set accessors
 */
function isWritableProperty(signature) {
    return signature.includes('get set');
}

/**
 * Escape special characters in documentation
 */
function escapeDocComment(text) {
    if (!text) return '';
    return text.replace(/\*\//g, '*\\/');
}

/**
 * Format a (possibly multi-line) description as doc comment lines, prefixing every line with
 * the comment's ` * ` so markdown such as lists, paragraphs and code blocks survives.
 */
function docCommentLines(text, indent) {
    return escapeDocComment(text).split('\n')
        .map(line => (line ? `${indent}* ${line}` : `${indent}*`))
        .join('\n') + '\n';
}

/**
 * Generate TypeScript definitions for a module
 */
function generateModuleDefinitions(moduleData) {
    let output = '';
    const moduleDoc = `/**\n${moduleData.description ? docCommentLines(moduleData.description, ' ') : ''} */\n`;

    // A module is a namespace, unless one of its members can't be declared in one: then it's an
    // interface, and the module a constant of that type in its parent namespace
    const fitsNamespace = moduleFitsNamespace(moduleData);
    const interfaceName = moduleInterfaceName(moduleData.name);
    const moduleExtras = MODULE_TYPESCRIPT_EXTRAS[moduleData.name];
    output += moduleExtras?.declarations ?? '';
    output += moduleDoc;
    output += fitsNamespace ? `declare namespace ${moduleData.name} {\n` : `interface ${interfaceName} {\n`;

    // Module methods
    for (const documentedMethod of moduleData.methods || []) {
        const extras = moduleExtras?.methods?.[documentedMethod.name];
        const method = methodWithExtras(documentedMethod, extras);
        output += `    /**\n`;
        if (method.description) {
            output += docCommentLines(method.description, '     ');
        }
        if (method.notes && method.notes.length > 0) {
            output += `     * @remarks ${method.notes.map(escapeDocComment).join(' ')}\n`;
        }
        if (method.params && method.params.length > 0) {
            for (const param of method.params) {
                const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
                output += `     * @param ${param.name}${desc}\n`;
            }
        }
        if (method.returns && method.returns.description) {
            output += `     * @returns ${escapeDocComment(method.returns.description)}\n`;
        }
        if (method.throws) {
            output += `     * @throws {Error} ${THROWS_DESCRIPTION}\n`;
        }
        output += `     */\n`;

        // Method signature — p.optional maps to TypeScript's optional parameter (name?: type),
        // p.rest to a rest parameter (...name: type)
        const params = (method.params || []).map(p => {
            return paramDeclaration(p, '    ', method.source === 'swift');
        }).join(', ');

        const documentedReturnType = method.source === 'swift' ? swiftTypeToTS(method.returns?.type, method.returns?.promiseType) : method.returns?.type;
        const returnType = method.returns
            ? returnDeclaration(method.returns, extras?.returns ?? documentedReturnType, '    ')
            : 'void';
        const typeParameters = extras?.typeParameters ? `<${extras.typeParameters}>` : '';

        // In an interface, a bare `new(...)` is a construct signature, not a method named `new`,
        // so the names that don't fit a namespace are quoted there
        const interfaceMethodName = NAMES_NOT_DECLARABLE_IN_NAMESPACE.has(method.name) ? `"${method.name}"` : method.name;
        output += fitsNamespace
            ? `    function ${method.name}${typeParameters}(${params}): ${returnType};\n\n`
            : `    ${interfaceMethodName}${typeParameters}(${params}): ${returnType};\n\n`;
    }

    // Module properties
    for (const prop of moduleData.properties || []) {
        output += `    /**\n`;
        if (prop.description) {
            output += docCommentLines(prop.description, '     ');
        }
        if (prop.notes && prop.notes.length > 0) {
            output += `     * @remarks ${prop.notes.map(escapeDocComment).join(' ')}\n`;
        }
        output += `     */\n`;

        const propType = prop.tsType || swiftTypeToTS(extractPropertyType(prop.signature));
        const writable = isWritableProperty(prop.signature);
        const keyword = fitsNamespace ? (writable ? 'let ' : 'const ') : (writable ? '' : 'readonly ');
        output += `    ${keyword}${prop.name}: ${propType};\n\n`;
    }

    output += `}\n\n`;

    if (!fitsNamespace) {
        const lastDot = moduleData.name.lastIndexOf('.');
        const leaf = moduleData.name.slice(lastDot + 1);
        output += lastDot === -1
            ? `${moduleDoc}declare const ${leaf}: ${interfaceName};\n\n`
            : `declare namespace ${moduleData.name.slice(0, lastDot)} {\n${moduleDoc.trimEnd().replace(/^/gm, '    ')}\n    const ${leaf}: ${interfaceName};\n}\n\n`;
    }

    // Type definitions for this module
    for (const typeDef of moduleData.types || []) {
        output += typeDef.type === 'jsclass' ? generateJSClassDefinition(typeDef) : generateTypeDefinition(typeDef);
    }

    // Shared object types its members refer to by name
    for (const typedef of moduleData.typedefs || []) {
        output += generateInterface(typedef);
    }

    // Event names its on()/off()/once() take, from the module's HSEventName enums
    for (const eventType of moduleData.eventTypes || []) {
        output += generateEventType(eventType);
    }

    return output;
}

/**
 * Generate a named union of string literals for a watcher's event names, so scripts can use them
 * as a type of their own (e.g. `Record<HSPowerEvent, () => void>`). Like interfaces, it's global.
 */
function generateEventType(eventType) {
    let output = '';
    // Unions can't document their members, so list the events, and when each is emitted, here
    const events = (eventType.events || [])
        .map((e) => `- \`"${e.name}"\`${e.description ? `: ${e.description}` : ''}`)
        .join('\n');
    const doc = [eventType.description, events].filter(Boolean).join('\n\n');
    if (doc) {
        output += `/**\n${docCommentLines(doc, ' ')} */\n`;
    }
    output += `type ${eventType.name} = ${eventType.tsType};\n\n`;
    return output;
}

/**
 * Generate a TypeScript interface for a shared object type declared with `- Typedef` in a doc
 * comment. Interfaces are global, like the classes for a module's types.
 */
function generateInterface(typedef) {
    let output = '';
    if (typedef.description) {
        output += `/**\n${docCommentLines(typedef.description, ' ')} */\n`;
    }
    output += `interface ${typedef.name} {\n`;
    for (const field of typedef.fields) {
        if (field.description) {
            output += `    /** ${escapeDocComment(field.description)} */\n`;
        }
        const type = typeWithFieldDocs(field.tsType || 'any', field.fields, '    ', escapeDocComment);
        output += `    ${memberKey(field)}: ${type};\n`;
    }
    output += `}\n\n`;
    return output;
}

/**
 * Generate a TypeScript `declare class` for an ES6 class parsed out of a JS enhancement
 * file (e.g. a fluent builder returned by a factory function). Unlike Swift-derived types,
 * every type here is already TS-shaped (from JSDoc), so no swiftTypeToTS conversion is applied.
 */
function generateJSClassDefinition(cls) {
    let output = '';

    output += `/**\n`;
    if (cls.description) {
        output += docCommentLines(cls.description, ' ');
    }
    output += ` */\n`;
    output += `declare class ${cls.name} {\n`;

    for (const prop of cls.properties || []) {
        output += `    /**\n`;
        if (prop.description) {
            output += docCommentLines(prop.description, '     ');
        }
        output += `     */\n`;
        output += `    ${prop.name}: ${prop.type};\n\n`;
    }

    for (const method of cls.methods || []) {
        output += `    /**\n`;
        if (method.description) {
            output += docCommentLines(method.description, '     ');
        }
        for (const param of method.params || []) {
            const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
            output += `     * @param ${param.name}${desc}\n`;
        }
        if (method.returns && method.returns.description) {
            output += `     * @returns ${escapeDocComment(method.returns.description)}\n`;
        }
        if (method.throws) {
            output += `     * @throws {Error} ${THROWS_DESCRIPTION}\n`;
        }
        output += `     */\n`;

        const params = (method.params || []).map(p => {
            const prefix = p.rest ? '...' : '';
            return `${prefix}${p.name}${p.optional ? '?' : ''}: ${p.type}`;
        }).join(', ');

        const returnType = method.returns ? method.returns.type : 'void';
        output += `    ${method.name}(${params}): ${returnType};\n\n`;
    }

    output += `}\n\n`;
    return output;
}

/**
 * Generate TypeScript definitions for a type
 */
function generateTypeDefinition(protocol) {
    let output = '';
    const typeName = protocol.name.replace(/API$/, '');

    output += `/**\n`;
    if (protocol.description) {
        output += docCommentLines(protocol.description, ' ');
    }
    output += ` */\n`;

    if (protocol.type === 'typedef') {
        // HSTypeAPI protocols: static methods as class, properties as interface
        output += `declare class ${typeName} {\n`;

        // Constructor if there's an init method
        const initMethod = (protocol.methods || []).find(m => m.name === 'init');
        if (initMethod) {
            output += `    /**\n`;
            if (initMethod.description) {
                output += docCommentLines(initMethod.description, '     ');
            }
            for (const param of initMethod.params || []) {
                const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
                output += `     * @param ${param.name}${desc}\n`;
            }
            output += `     */\n`;

            const params = (initMethod.params || []).map(p => {
                return paramDeclaration(p, '    ');
            }).join(', ');

            output += `    constructor(${params});\n\n`;
        }

        // Static methods
        for (const method of protocol.methods || []) {
            if (method.name === 'init') continue; // Already handled as constructor

            output += `    /**\n`;
            if (method.description) {
                output += docCommentLines(method.description, '     ');
            }
            if (method.notes && method.notes.length > 0) {
                output += `     * @remarks ${method.notes.map(escapeDocComment).join(' ')}\n`;
            }
            for (const param of method.params || []) {
                const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
                output += `     * @param ${param.name}${desc}\n`;
            }
            if (method.returns && method.returns.description) {
                output += `     * @returns ${escapeDocComment(method.returns.description)}\n`;
            }
            if (method.throws) {
                output += `     * @throws {Error} ${THROWS_DESCRIPTION}\n`;
            }
            output += `     */\n`;

            const params = (method.params || []).map(p => {
                return paramDeclaration(p, '    ');
            }).join(', ');

            const returnType = method.returns ? returnDeclaration(method.returns, swiftTypeToTS(method.returns.type, method.returns.promiseType), '    ') : 'void';
            const staticPrefix = method.isStatic ? 'static ' : '';

            output += `    ${staticPrefix}${method.name}(${params}): ${returnType};\n\n`;
        }

        // Properties as instance members
        for (const prop of protocol.properties || []) {
            output += `    /**\n`;
            if (prop.description) {
                output += docCommentLines(prop.description, '     ');
            }
            if (prop.notes && prop.notes.length > 0) {
                output += `     * @remarks ${prop.notes.map(escapeDocComment).join(' ')}\n`;
            }
            output += `     */\n`;
            const propType = prop.tsType || swiftTypeToTS(extractPropertyType(prop.signature));
            const readonlyPrefix = isWritableProperty(prop.signature) ? '' : 'readonly ';
            output += `    ${readonlyPrefix}${prop.name}: ${propType};\n\n`;
        }

        output += `}\n\n`;
    } else {
        // Regular class with instance methods
        output += `declare class ${typeName} {\n`;

        // Constructor
        const initMethod = (protocol.methods || []).find(m => m.name === 'init');
        if (initMethod) {
            output += `    /**\n`;
            if (initMethod.description) {
                output += docCommentLines(initMethod.description, '     ');
            }
            for (const param of initMethod.params || []) {
                const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
                output += `     * @param ${param.name}${desc}\n`;
            }
            output += `     */\n`;

            const params = (initMethod.params || []).map(p => {
                return paramDeclaration({ ...p, optional: false }, '    ');
            }).join(', ');

            output += `    constructor(${params});\n\n`;
        }

        // Properties
        for (const prop of protocol.properties || []) {
            output += `    /**\n`;
            if (prop.description) {
                output += docCommentLines(prop.description, '     ');
            }
            if (prop.notes && prop.notes.length > 0) {
                output += `     * @remarks ${prop.notes.map(escapeDocComment).join(' ')}\n`;
            }
            output += `     */\n`;
            const propType = prop.tsType || swiftTypeToTS(extractPropertyType(prop.signature));
            const readonlyPrefix = isWritableProperty(prop.signature) ? '' : 'readonly ';
            output += `    ${readonlyPrefix}${prop.name}: ${propType};\n\n`;
        }

        // Methods
        for (const method of protocol.methods || []) {
            if (method.name === 'init') continue; // Already handled

            output += `    /**\n`;
            if (method.description) {
                output += docCommentLines(method.description, '     ');
            }
            if (method.notes && method.notes.length > 0) {
                output += `     * @remarks ${method.notes.map(escapeDocComment).join(' ')}\n`;
            }
            for (const param of method.params || []) {
                const desc = param.description ? ` ${escapeDocComment(param.description)}` : '';
                output += `     * @param ${param.name}${desc}\n`;
            }
            if (method.returns && method.returns.description) {
                output += `     * @returns ${escapeDocComment(method.returns.description)}\n`;
            }
            if (method.throws) {
                output += `     * @throws {Error} ${THROWS_DESCRIPTION}\n`;
            }
            output += `     */\n`;

            const params = (method.params || []).map(p => {
                return paramDeclaration(p, '    ');
            }).join(', ');

            const returnType = method.returns ? returnDeclaration(method.returns, swiftTypeToTS(method.returns.type, method.returns.promiseType), '    ') : 'void';

            output += `    ${method.name}(${params}): ${returnType};\n\n`;
        }

        output += `}\n\n`;
    }

    return output;
}

/**
 * Main execution
 */
function main() {
    console.log('Generating TypeScript definitions for Hammerspoon 2...\n');

    // Load index
    const indexPath = path.join(JSON_DIR, 'index.json');
    const index = JSON.parse(fs.readFileSync(indexPath, 'utf8'));

    let output = '';

    // Header
    output += `// TypeScript definitions for Hammerspoon 2\n`;
    output += `// Auto-generated from API documentation\n`;
    output += `// DO NOT EDIT - Regenerate using: npm run docs:typescript\n\n`;

    // Global types first
    if (index.types) {
        const typesPath = path.join(JSON_DIR, 'types.json');
        const typesData = JSON.parse(fs.readFileSync(typesPath, 'utf8'));

        output += `// ========================================\n`;
        output += `// Global Types\n`;
        output += `// ========================================\n\n`;

        for (const protocol of typesData.types || []) {
            output += generateTypeDefinition(protocol);
        }
    }

    // Module definitions
    output += `// ========================================\n`;
    output += `// Modules\n`;
    output += `// ========================================\n\n`;

    for (const module of index.modules) {
        const modulePath = path.join(JSON_DIR, `${module.name}.json`);
        const moduleData = JSON.parse(fs.readFileSync(modulePath, 'utf8'));
        output += generateModuleDefinitions(moduleData);
    }

    // Write output file
    fs.writeFileSync(OUTPUT_FILE, output);
    console.log(`✅ TypeScript definitions generated successfully!`);
    console.log(`   Output: ${OUTPUT_FILE}`);
    console.log(`   Size: ${(output.length / 1024).toFixed(2)} KB`);
}

if (require.main === module) {
    main();
}

module.exports = { generateModuleDefinitions, moduleFitsNamespace };
