/* neno-run.js: runs a Neno 0.2 server program (a static linux-arm64 program file) in plain JavaScript.
 *
 * What it is: a small aarch64 interpreter (only the instructions the 154 fixed pieces of Neno 0.2 use, 55 forms, listed in OPS below)
 * and a fake Linux system call layer (socket, bind, listen, accept, read, write, a store file kept in memory, clock, random, memory calls).
 * No real network, no real file: each browser request is handed to the program as one queued connection and its answer is read back.
 * Written for this site; no third party code. Works in a page, a worker, a service worker (importScripts) and Node (require).
 *
 *   const m = new NenoRun.Machine(elfBytes, { files: {"store.log": bytes}, onSync(name, bytes) {}, fixedClock: false });
 *   m.start();                                   // runs the start up until the program waits in accept()
 *   const res = m.handle(requestBytes);          // Uint8Array of the answer ("HTTP/1.1 200 OK ...")
 *   NenoRun.request("GET", "/api/todos", headers, body)   -> Uint8Array request bytes
 *   NenoRun.parseResponse(bytes)                  -> { status, statusText, headers: [[k, v]...], body: Uint8Array }
 */
(function (root) {
  'use strict';

  var PAGE_BITS = 12, PAGE = 1 << PAGE_BITS, NPAGES = 1 << (32 - PAGE_BITS);
  var CODE_BASE_GUESS = 0x400000;
  var ENOENT = 2, EBADF = 9, EFAULT = 14, EINVAL = 22, ENOSYS = 38, ENOMEM = 12, EACCES = 13, ENOTSOCK = 88;
  var MAX_RESERVE = 1 << 30;       // the biggest never-used range mmap gives; the start stub of a program asks for more and retries with 1/8 less
  var MMAP_BASE = 0x60000000, STACK_TOP = 0x7ff00000, STACK_SIZE = 0x100000, HEAP_GAP = 0x100000;

  function Fault(msg) { this.message = msg; }
  Fault.prototype = Object.create(Error.prototype);

  // ---- op numbers (the instruction forms the interpreter knows) -----------------------------------------------------------------------
  var OPS = [
    'UNK', 'NOP', 'ADR', 'MOVI', 'MOVK',
    'ADDI64', 'SUBI64', 'ADDSI64', 'SUBSI64', 'ADDI32', 'SUBI32', 'ADDSI32', 'SUBSI32',
    'ADDR64', 'SUBR64', 'ADDSR64', 'SUBSR64', 'ADDR32', 'SUBR32', 'ADDSR32', 'SUBSR32',
    'AND64', 'ORR64', 'EOR64', 'ANDS64', 'AND32', 'ORR32', 'EOR32', 'ANDS32',
    'ANDI64', 'ORRI64', 'EORI64', 'ANDSI64', 'ANDI32', 'ORRI32', 'EORI32', 'ANDSI32',
    'UBFM64', 'SBFM64', 'BFM64', 'UBFM32', 'SBFM32', 'BFM32',
    'LSLV64', 'LSRV64', 'ASRV64', 'RORV64', 'LSLV32', 'LSRV32', 'ASRV32', 'RORV32',
    'MADD64', 'MSUB64', 'MADD32', 'MSUB32', 'SMULH', 'UMULH', 'SDIV64', 'UDIV64', 'SDIV32', 'UDIV32',
    'CSEL64', 'CSINC64', 'CSINV64', 'CSNEG64', 'CSEL32', 'CSINC32', 'CSINV32', 'CSNEG32',
    'CCMP64', 'CCMN64', 'CCMP32', 'CCMN32', 'CCMPI64', 'CCMNI64', 'CCMPI32', 'CCMNI32',
    'B', 'BL', 'BR', 'BLR', 'RET', 'BCOND', 'CBZ64', 'CBNZ64', 'CBZ32', 'CBNZ32', 'TBZ', 'TBNZ', 'SVC', 'BRK',
    'LD8', 'LD16', 'LD32', 'LD64', 'LDS8_64', 'LDS8_32', 'LDS16_64', 'LDS16_32', 'LDS32_64', 'ST8', 'ST16', 'ST32', 'ST64',
    'LDP64', 'STP64', 'LDP32', 'STP32', 'LDPSW', 'LDQ', 'STQ', 'LDD', 'STD', 'LDS', 'STS', 'LDPQ', 'STPQ', 'MOVIV'
  ];
  var K = {};
  OPS.forEach(function (n, i) { K[n] = i; });
  var K_UNK = K.UNK;

  // ---- decoding ------------------------------------------------------------------------------------------------------------------------
  function decodeBitMasks(N, imms, immr, is64) {
    // ARM pseudocode DecodeBitMasks for a logical immediate; returns BigInt or null when reserved
    var x = (N << 6) | ((~imms) & 0x3f), len = -1, i;
    for (i = 6; i >= 0; i--) { if ((x >> i) & 1) { len = i; break; } }
    if (len < 1) return null;
    var esize = 1 << len;
    if (!is64 && N) return null;
    var levels = (1 << len) - 1, S = imms & levels, Rr = immr & levels;
    if (S === levels) return null;
    var welem = (1n << BigInt(S + 1)) - 1n, e = BigInt(esize), r = BigInt(Rr % esize);
    var mask = (1n << e) - 1n;
    welem = ((welem >> r) | (welem << (e - r))) & mask;
    var total = is64 ? 64 : 32, out = 0n;
    for (var p = 0; p < total; p += esize) out |= welem << BigInt(p);
    return out;
  }

  function sext(v, bits) { return (v << (32 - bits)) >> (32 - bits); }

  function Decoded(n) {
    this.op = new Uint8Array(n); this.a = new Int32Array(n); this.b = new Int32Array(n); this.c = new Int32Array(n); this.d = new Int32Array(n);
  }

  // register field: 31 means the zero register (read index 31, write index 33 = sink) or the stack pointer (index 32)
  function rdZ(r) { return r === 31 ? 33 : r; }
  function rnZ(r) { return r === 31 ? 31 : r; }
  function rSP(r) { return r === 31 ? 32 : r; }

  function decodeAll(code, codeBase) {
    var n = code.length, dd = new Decoded(n), op = dd.op, A = dd.a, B = dd.b, C = dd.c, D = dd.d;
    var stat = {};
    for (var i = 0; i < n; i++) {
      var w = code[i], pc = codeBase + i * 4;
      var k = decodeOne(w, pc, i, n);
      if (!k) { op[i] = K_UNK; A[i] = 0; continue; }
      op[i] = K[k[0]]; A[i] = k[1] | 0; B[i] = k[2] | 0; C[i] = k[3] | 0; D[i] = k[4] | 0;
    }
    return dd;
  }

  function decodeOne(w, pc, idx, n) {
    var sf = w >>> 31, rd = w & 31, rn = (w >>> 5) & 31, rm = (w >>> 16) & 31, t;
    var top = (w >>> 25) & 15;
    // ---- data processing immediate -------------------------------------------------------------------------------------------------
    if ((top & 14) === 8) {
      var sub = (w >>> 23) & 7;
      if (sub === 0 || sub === 1) {      // adr / adrp
        var immlo = (w >>> 29) & 3, immhi = (w >>> 5) & 0x7ffff, imm = sext((immhi << 2) | immlo, 21);
        var val;
        if (sf) val = BigInt.asUintN(64, (BigInt(pc) & ~0xfffn) + (BigInt(imm) << 12n));
        else val = BigInt.asUintN(64, BigInt(pc) + BigInt(imm));
        return ['ADR', rdZ(rd), 0, Number(val & 0xffffffffn), Number(val >> 32n)];
      }
      if (sub === 2) {      // add / sub immediate
        var opb = (w >>> 30) & 1, S = (w >>> 29) & 1, sh = (w >>> 22) & 1, imm12 = (w >>> 10) & 0xfff;
        var imm = sh ? imm12 << 12 : imm12;
        var name = (opb ? 'SUB' : 'ADD') + (S ? 'SI' : 'I') + (sf ? '64' : '32');
        return [name, S ? rdZ(rd) : rSP(rd), rSP(rn), imm, 0];
      }
      if (sub === 4) {                   // logical immediate
        var opc = (w >>> 29) & 3, N = (w >>> 22) & 1, immr = (w >>> 16) & 63, imms = (w >>> 10) & 63;
        var m = decodeBitMasks(N, imms, immr, !!sf);
        if (m === null) return null;
        var nm = ['AND', 'ORR', 'EOR', 'ANDS'][opc] + 'I' + (sf ? '64' : '32');
        return [nm, opc === 3 ? rdZ(rd) : rSP(rd), rnZ(rn), Number(m & 0xffffffffn), Number(m >> 32n)];
      }
      if (sub === 5) {                   // move wide
        var opc = (w >>> 29) & 3, hw = (w >>> 21) & 3, imm16 = (w >>> 5) & 0xffff;
        if (!sf && hw > 1) return null;
        if (opc === 1) return null;
        if (opc === 3) return ['MOVK', rdZ(rd), 0, imm16, hw * 16 | (sf ? 0x100 : 0)];
        var v = BigInt(imm16) << BigInt(hw * 16);
        if (opc === 0) v = ~v;
        v = BigInt.asUintN(sf ? 64 : 32, v);
        return ['MOVI', rdZ(rd), 0, Number(v & 0xffffffffn), Number(v >> 32n)];
      }
      if (sub === 6) {                   // bitfield
        var opc = (w >>> 29) & 3, N = (w >>> 22) & 1, immr = (w >>> 16) & 63, imms = (w >>> 10) & 63;
        if (N !== sf || opc === 3) return null;
        if (!sf && (immr > 31 || imms > 31)) return null;
        var nm = ['SBFM', 'BFM', 'UBFM'][opc] + (sf ? '64' : '32');
        return [nm, rdZ(rd), rnZ(rn), immr, imms];
      }
      return null;
    }
    // ---- branches, exceptions, system ----------------------------------------------------------------------------------------------
    if ((top & 14) === 10) {
      if (((w >>> 26) & 31) === 5) {      // b / bl
        var off = sext(w & 0x3ffffff, 26), target = idx + off;
        return [sf ? 'BL' : 'B', 0, 0, target, codeBaseMark(pc + 4)];
      }
      if (((w >>> 25) & 0x3f) === 0x1a) { // cbz / cbnz
        var nz = (w >>> 24) & 1, off = sext((w >>> 5) & 0x7ffff, 19);
        return [(nz ? 'CBNZ' : 'CBZ') + (sf ? '64' : '32'), rnZ(rd), 0, idx + off, 0];
      }
      if (((w >>> 25) & 0x3f) === 0x1b) { // tbz / tbnz
        var nz = (w >>> 24) & 1, bit = (sf << 5) | ((w >>> 19) & 31), off = sext((w >>> 5) & 0x3fff, 14);
        return [nz ? 'TBNZ' : 'TBZ', rnZ(rd), bit, idx + off, 0];
      }
      if ((w & 0xff000010) === 0x54000000) { // b.cond
        var off = sext((w >>> 5) & 0x7ffff, 19);
        return ['BCOND', w & 15, 0, idx + off, 0];
      }
      if (((w & 0xfe1f0000)) >>> 0 === 0xd61f0000 && (w & 0x1f) === 0 && ((w >>> 10) & 63) === 0) { // br / blr / ret
        var opc = (w >>> 21) & 15;
        if (opc === 0) return ['BR', 0, rnZ(rn), 0, 0];
        if (opc === 1) return ['BLR', 0, rnZ(rn), 0, codeBaseMark(pc + 4)];
        if (opc === 2) return ['RET', 0, rnZ(rn), 0, 0];
        return null;
      }
      if (((w & 0xffe0001f)) >>> 0 === 0xd4000001) return ['SVC', 0, 0, (w >>> 5) & 0xffff, 0];
      if (((w & 0xffe0001f)) >>> 0 === 0xd4200000) return ['BRK', 0, 0, (w >>> 5) & 0xffff, 0];
      if (((w & 0xfffff01f)) >>> 0 === 0xd503201f) return ['NOP', 0, 0, 0, 0];        // hint (nop, dgh, yield ...): no effect
      return null;
    }
    // ---- loads and stores ----------------------------------------------------------------------------------------------------------
    if ((top & 5) === 4) {
      var V = (w >>> 26) & 1, size = (w >>> 30) & 3, opc = (w >>> 22) & 3;
      if (((w >>> 27) & 7) === 7 && ((w >>> 24) & 3) <= 1) {      // load / store register
        var Rn = rSP(rn), Rt = V ? rd : rdZ(rd), mode, off, regx = 0;
        if ((w >>> 24) & 1) { mode = 0; off = ((w >>> 10) & 0xfff) * (V && size === 0 && (opc & 2) ? 16 : (1 << size)); }
        else {
          var b21 = (w >>> 21) & 1, o2 = (w >>> 10) & 3;
          if (b21) {
            if (o2 !== 2) return null;
            mode = 3; off = rm; regx = (w >>> 13) & 7 | (((w >>> 12) & 1) << 3);   // option + S
          } else {
            off = sext((w >>> 12) & 0x1ff, 9);
            if (o2 === 0) mode = 0; else if (o2 === 1) mode = 2; else if (o2 === 3) mode = 1; else return null;
          }
        }
        var name;
        if (!V) {
          if (opc === 0) name = ['ST8', 'ST16', 'ST32', 'ST64'][size];
          else if (opc === 1) name = ['LD8', 'LD16', 'LD32', 'LD64'][size];
          else if (opc === 2) name = ['LDS8_64', 'LDS16_64', 'LDS32_64', null][size];
          else name = ['LDS8_32', 'LDS16_32', null, null][size];
          if (!name) return null;
          if (opc === 0) Rt = rd;                           // a store reads the zero register (index 31)
        } else {
          if (size === 0 && (opc & 2)) name = (opc & 1) ? 'LDQ' : 'STQ';
          else if (size === 2 && opc < 2) name = opc ? 'LDS' : 'STS';
          else if (size === 3 && opc < 2) name = opc ? 'LDD' : 'STD';
          else return null;
        }
        return [name, Rt, Rn, off, mode | (regx << 4)];
      }
      if (((w >>> 27) & 7) === 5 && ((w >>> 23) & 3) !== 0) {     // load / store pair
        var opc2 = (w >>> 30) & 3, L = (w >>> 22) & 1, tp = (w >>> 23) & 3, imm7 = sext((w >>> 15) & 0x7f, 7), rt2 = (w >>> 10) & 31;
        var mode = tp === 1 ? 2 : tp === 3 ? 1 : 0, Rn = rSP(rn), name, off;
        if (!V) {
          if (opc2 === 2) { name = L ? 'LDP64' : 'STP64'; off = imm7 * 8; }
          else if (opc2 === 0) { name = L ? 'LDP32' : 'STP32'; off = imm7 * 4; }
          else if (opc2 === 1 && L) { name = 'LDPSW'; off = imm7 * 4; }
          else return null;
          // a store of the zero register reads index 31 (zero)
          return [name, L ? rdZ(rd) : rd, Rn, off, mode | (L ? rdZ(rt2) : rt2) << 4];
        }
        if (opc2 === 2) return [L ? 'LDPQ' : 'STPQ', rd, Rn, imm7 * 16, mode | rt2 << 4];
        return null;
      }
      return null;
    }
    // ---- data processing register --------------------------------------------------------------------------------------------------
    if ((top & 7) === 5) {
      var b24 = (w >>> 24) & 1, b21 = (w >>> 21) & 1;
      if (!b24) {
        if (((w >>> 21) & 7) < 8 && !b21 || (w >>> 21) & 1 || true) {}
      }
      // logical (shifted register) and add/sub (shifted / extended register)
      if (((w >>> 24) & 0x1f) === 0x0a) {   // logical shifted
        var opc = (w >>> 29) & 3, sh = (w >>> 22) & 3, N = (w >>> 21) & 1, amt = (w >>> 10) & 63;
        if (!sf && amt > 31) return null;
        if (N) return null;     // bic, orn, eon: not used by the fixed pieces
        var nm = ['AND', 'ORR', 'EOR', 'ANDS'][opc] + (sf ? '64' : '32');
        return [nm, rdZ(rd), rnZ(rn), rnZ(rm), sh << 8 | amt];
      }
      if (((w >>> 24) & 0x1f) === 0x0b) {   // add / sub shifted or extended register
        var opb = (w >>> 30) & 1, S = (w >>> 29) & 1;
        var nm = (opb ? 'SUB' : 'ADD') + (S ? 'SR' : 'R') + (sf ? '64' : '32');
        if (!((w >>> 21) & 1)) {            // shifted
          var sh = (w >>> 22) & 3, amt = (w >>> 10) & 63;
          if (sh === 3 || (!sf && amt > 31)) return null;
          return [nm, S ? rdZ(rd) : rdZ(rd), rnZ(rn), rnZ(rm), sh << 8 | amt];
        }
        if (((w >>> 22) & 3) !== 0) return null;
        var opt = (w >>> 13) & 7, amt = (w >>> 10) & 7;
        if (amt > 4) return null;
        // extended: the destination and the first register may be the stack pointer
        return [nm, S ? rdZ(rd) : rSP(rd), rSP(rn), rnZ(rm), 0x400 | opt << 4 | amt];
      }
      if (((w >>> 21) & 0xff) === 0xd2 && !((w >>> 29) & 0 )) {      // conditional compare 11010010
        var opb = (w >>> 30) & 1, S = (w >>> 29) & 1;
        if (!S) return null;
        var imm = (w >>> 11) & 1, cond = (w >>> 12) & 15, nzcv = w & 15;
        var nm = (opb ? 'CCMP' : 'CCMN') + (imm ? 'I' : '') + (sf ? '64' : '32');
        return [nm, rnZ(rn), imm ? rm : rnZ(rm), cond, nzcv];
      }
      if (((w >>> 21) & 0xff) === 0xd4) {       // conditional select 11010100
        var opb = (w >>> 30) & 1, S = (w >>> 29) & 1, o2 = (w >>> 10) & 3, cond = (w >>> 12) & 15;
        if (S || o2 > 1) return null;
        var nm = ['CSEL', 'CSINC', 'CSINV', 'CSNEG'][opb * 2 + o2] + (sf ? '64' : '32');
        return [nm, rdZ(rd), rnZ(rn), rnZ(rm), cond];
      }
      if (((w >>> 21) & 0xff) === 0xd6 && ((w >>> 30) & 1) === 0) {   // data processing 2 source
        var opcode = (w >>> 10) & 63, nm;
        if (opcode === 2) nm = 'UDIV'; else if (opcode === 3) nm = 'SDIV';
        else if (opcode === 8) nm = 'LSLV'; else if (opcode === 9) nm = 'LSRV'; else if (opcode === 10) nm = 'ASRV'; else if (opcode === 11) nm = 'RORV';
        else return null;
        return [nm + (sf ? '64' : '32'), rdZ(rd), rnZ(rn), rnZ(rm), 0];
      }
      if (((w >>> 24) & 0x1f) === 0x1b) {       // data processing 3 source
        var op31 = (w >>> 21) & 7, o0 = (w >>> 15) & 1, ra = (w >>> 10) & 31;
        if ((w >>> 29) & 3) return null;
        if (op31 === 0) return [(o0 ? 'MSUB' : 'MADD') + (sf ? '64' : '32'), rdZ(rd), rnZ(rn), rnZ(rm), ra];
        if (sf && op31 === 2 && !o0 && ra === 31) return ['SMULH', rdZ(rd), rnZ(rn), rnZ(rm), 0];
        if (sf && op31 === 6 && !o0 && ra === 31) return ['UMULH', rdZ(rd), rnZ(rn), rnZ(rm), 0];
        return null;
      }
      return null;
    }
    // ---- SIMD: movi vD.2d, #imm ----------------------------------------------------------------------------------------------------
    if ((w & 0xfff8fc00) === 0x6f00e400) {
      var abc = (w >>> 16) & 7, defgh = (w >>> 5) & 31, imm8 = (abc << 5) | defgh, lo = 0, hi = 0, i2;
      var bytes = [];
      for (i2 = 0; i2 < 8; i2++) bytes.push(((imm8 >> i2) & 1) ? 0xff : 0);
      for (i2 = 0; i2 < 4; i2++) { lo |= bytes[i2] << (8 * i2); hi |= bytes[i2 + 4] << (8 * i2); }
      return ['MOVIV', rd, 0, lo, hi];
    }
    return null;
  }

  // the return address of bl/blr is stored in field d as a plain number (it fits 32 bits)
  function codeBaseMark(x) { return x | 0; }

  // ---- the machine ---------------------------------------------------------------------------------------------------------------------
  function parseElf(blob) {
    if (blob[0] !== 0x7f || blob[1] !== 0x45 || blob[2] !== 0x4c || blob[3] !== 0x46 || blob[4] !== 2 || blob[5] !== 1) throw new Error('not an ELF64 little endian file');
    var dv = new DataView(blob.buffer, blob.byteOffset, blob.byteLength);
    var machine = dv.getUint16(18, true);
    if (machine !== 183) throw new Error('machine ' + machine + ' is not aarch64');
    var entry = Number(dv.getBigUint64(24, true)), phoff = Number(dv.getBigUint64(32, true));
    var phentsize = dv.getUint16(54, true), phnum = dv.getUint16(56, true), loads = [];
    for (var i = 0; i < phnum; i++) {
      var p = phoff + i * phentsize, type = dv.getUint32(p, true);
      if (type === 3 || type === 2) throw new Error('ELF has an interpreter or a dynamic section');
      if (type === 1) loads.push({
        flags: dv.getUint32(p + 4, true), off: Number(dv.getBigUint64(p + 8, true)), vaddr: Number(dv.getBigUint64(p + 16, true)),
        filesz: Number(dv.getBigUint64(p + 32, true)), memsz: Number(dv.getBigUint64(p + 40, true))
      });
    }
    return { entry: entry, loads: loads };
  }

  function Machine(elf, opts) {
    opts = opts || {};
    this.opts = opts;
    var e = parseElf(elf), self = this;
    this.P8 = new Array(NPAGES); this.P32 = new Array(NPAGES);
    this.OK = new Uint8Array(NPAGES);          // 1 = the page may be used (made when first touched)
    this.mapped = [];                           // [lo, hi) ranges that exist (also the ones without access): a map call that overlaps one fails like in the reference emulator
    this.R = new Uint32Array(34 * 2);           // x0..x30, 31 = zero, 32 = sp, 33 = sink; each as low word, high word
    this.V = new Uint32Array(32 * 4);
    this.fl = { n: 0, z: 0, c: 0, v: 0 };
    this.insns = 0;
    this.listen = false; this.port = null; this.queue = []; this.conns = []; this.fds = new Map(); this.nextFd = 3;
    this.files = {};                            // name -> Uint8Array (the store)
    var fo = opts.files || {};
    for (var nm in fo) this.files[nm] = fo[nm].slice();
    this.openFiles = new Map(); this.nextFile = 100;
    this.stderr = [];
    this.exitCode = null; this.reason = 'idle'; this.fault = null;
    this.syscallLog = opts.log ? [] : null;
    this.clockNs = (opts.clockStart || 1700000000) * 1e9;
    this.randCounter = 0;
    this.env = opts.env || {};
    var codeSeg = null, top = 0;
    e.loads.forEach(function (s) {
      var lo = s.vaddr & ~(PAGE - 1), hi = (s.vaddr + s.memsz + PAGE - 1) & ~(PAGE - 1);
      if ((s.flags & 1) && (s.flags & 2)) throw new Error('segment is both writable and executable');
      self.mapRange(lo, hi - lo, true);
      self.writeBytes(s.vaddr, elf.subarray(s.off, s.off + s.filesz));
      if (hi > top) top = hi;
      if (s.flags & 1) codeSeg = s;
    });
    if (!codeSeg) throw new Error('no executable segment');
    this.codeBase = codeSeg.vaddr;
    var nwords = codeSeg.memsz >>> 2;
    var code = new Uint32Array(nwords);
    var cb = elf.subarray(codeSeg.off, codeSeg.off + codeSeg.filesz);
    new Uint8Array(code.buffer).set(cb);
    this.dec = decodeAll(code, this.codeBase);
    this.ip = (e.entry - this.codeBase) >>> 2;
    this.brkStart = this.brkCur = top + HEAP_GAP; this.brkMapped = this.brkStart;
    this.mmapNext = MMAP_BASE;
    this.mapRange(STACK_TOP - STACK_SIZE, STACK_SIZE, true);
    this.R[64] = STACK_TOP - 0x100;            // sp
    this.state = 'new';
  }

  var P = Machine.prototype;

  P.overlaps = function (lo, hi) {
    for (var i = 0; i < this.mapped.length; i++) { var r = this.mapped[i]; if (lo < r[1] && r[0] < hi) return true; }
    return false;
  };
  // accessible = true: the pages are usable (made empty when first touched); false: the range exists but any access faults until mprotect
  P.mapRange = function (lo, size, accessible) {
    var hi = lo + size;
    if (lo < 0 || hi > 0x100000000 || this.overlaps(lo, hi)) return false;
    this.mapped.push([lo, hi]);
    if (accessible) this.OK.fill(1, lo >>> PAGE_BITS, hi >>> PAGE_BITS);
    return true;
  };
  P.page = function (ea) {
    var idx = ea >>> PAGE_BITS;
    if (ea < 0 || ea > 0xffffffff || !this.OK[idx]) throw new Fault('memory fault at address ' + (ea >>> 0).toString(16) + ' pc ' + (this.codeBase + this.ip * 4).toString(16));
    var buf = new ArrayBuffer(PAGE);
    this.P8[idx] = new Uint8Array(buf); this.P32[idx] = new Uint32Array(buf);
    return this.P8[idx];
  };
  P.writeBytes = function (addr, bytes) {
    for (var i = 0; i < bytes.length;) {
      var ea = addr + i, pg = this.P8[ea >>> PAGE_BITS] || this.page(ea), off = ea & (PAGE - 1), n = Math.min(PAGE - off, bytes.length - i);
      pg.set(bytes.subarray(i, i + n), off); i += n;
    }
  };
  P.readBytes = function (addr, len) {
    var out = new Uint8Array(len);
    for (var i = 0; i < len;) {
      var ea = addr + i, pg = this.P8[ea >>> PAGE_BITS] || this.page(ea), off = ea & (PAGE - 1), n = Math.min(PAGE - off, len - i);
      out.set(pg.subarray(off, off + n), i); i += n;
    }
    return out;
  };
  P.readCStr = function (addr, max) {
    var out = [];
    for (var i = 0; i < max; i++) {
      var b = this.readBytes(addr + i, 1)[0];
      if (!b) break;
      out.push(b);
    }
    return new Uint8Array(out);
  };
  P.rd32 = function (ea) { var pg = this.P8[ea >>> PAGE_BITS] || this.page(ea); if ((ea & PAGE - 1) <= PAGE - 4) return (pg[ea & (PAGE - 1)] | pg[(ea & (PAGE - 1)) + 1] << 8 | pg[(ea & (PAGE - 1)) + 2] << 16 | pg[(ea & (PAGE - 1)) + 3] << 24) >>> 0; var b = this.readBytes(ea, 4); return (b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24) >>> 0; };
  P.wr32 = function (ea, v) { this.writeBytes(ea, new Uint8Array([v & 255, (v >>> 8) & 255, (v >>> 16) & 255, (v >>> 24) & 255])); };
  P.wr64 = function (ea, lo, hi) { this.wr32(ea, lo); this.wr32(ea + 4, hi); };

  // ---- the CPU loop --------------------------------------------------------------------------------------------------------------------
  var M0 = 0, M1 = 0;     // results of op2()
  function shiftRight64(lo, hi, n, arith) {     // result in M0, M1
    if (n === 0) { M0 = lo; M1 = hi; return; }
    if (n < 32) { M0 = ((lo >>> n) | (hi << (32 - n))) >>> 0; M1 = arith ? (hi | 0) >> n >>> 0 : hi >>> n; }
    else if (n === 32) { M0 = hi; M1 = arith ? ((hi | 0) >> 31) >>> 0 : 0; }
    else { M0 = arith ? (hi | 0) >> (n - 32) >>> 0 : hi >>> (n - 32); M1 = arith ? ((hi | 0) >> 31) >>> 0 : 0; }
  }
  function shiftLeft64(lo, hi, n) {
    if (n === 0) { M0 = lo; M1 = hi; return; }
    if (n < 32) { M1 = ((hi << n) | (lo >>> (32 - n))) >>> 0; M0 = (lo << n) >>> 0; }
    else if (n === 32) { M1 = lo; M0 = 0; }
    else { M1 = (lo << (n - 32)) >>> 0; M0 = 0; }
  }
  function rotRight64(lo, hi, n) {
    n &= 63;
    if (n === 0) { M0 = lo; M1 = hi; return; }
    if (n >= 32) { var t = lo; lo = hi; hi = t; n -= 32; if (n === 0) { M0 = lo; M1 = hi; return; } }
    M0 = ((lo >>> n) | (hi << (32 - n))) >>> 0; M1 = ((hi >>> n) | (lo << (32 - n))) >>> 0;
  }
  // operand 2 of a register instruction: mode d = (shift type << 8 | amount) for a shifted register, 0x400 | option << 4 | amount for an extended one
  function op2(R, rm, d, is64) {
    var lo = R[2 * rm], hi = R[2 * rm + 1];
    if (d & 0x400) {
      var opt = (d >> 4) & 7, amt = d & 7;
      switch (opt & 3) {
        case 0: lo &= 0xff; hi = 0; if (opt & 4) { if (lo & 0x80) { lo = (lo | 0xffffff00) >>> 0; hi = 0xffffffff; } } break;
        case 1: lo &= 0xffff; hi = 0; if (opt & 4) { if (lo & 0x8000) { lo = (lo | 0xffff0000) >>> 0; hi = 0xffffffff; } } break;
        case 2: hi = 0; if (opt & 4) { if (lo & 0x80000000) hi = 0xffffffff; } break;
        default: break;
      }
      if (amt) { shiftLeft64(lo, hi, amt); lo = M0; hi = M1; }
      M0 = lo; M1 = hi; return;
    }
    var ty = d >> 8, am = d & 63;
    if (am === 0) { M0 = lo; M1 = hi; return; }
    if (!is64) { M1 = 0; var v = lo; M0 = (ty === 0 ? v << am : ty === 1 ? v >>> am : ty === 2 ? (v | 0) >> am : ((v >>> am) | (v << (32 - am)))) >>> 0; return; }
    if (ty === 0) shiftLeft64(lo, hi, am); else if (ty === 1) shiftRight64(lo, hi, am, false); else if (ty === 2) shiftRight64(lo, hi, am, true); else rotRight64(lo, hi, am);
  }
  function mulhiU32(a, b) {      // high 32 bits of the 64 bit product of two unsigned 32 bit numbers
    var a0 = a & 0xffff, a1 = a >>> 16, b0 = b & 0xffff, b1 = b >>> 16;
    var t = a1 * b0 + ((a0 * b0) >>> 16), u = a0 * b1 + (t & 0xffff);
    return (a1 * b1 + (t >>> 16) + (u >>> 16)) >>> 0;
  }
  function toBig(lo, hi) { return (BigInt(hi) << 32n) | BigInt(lo); }
  function condHolds(c, n, z, cf, v) {
    var r;
    switch (c >> 1) {
      case 0: r = z === 1; break;
      case 1: r = cf === 1; break;
      case 2: r = n === 1; break;
      case 3: r = v === 1; break;
      case 4: r = cf === 1 && z === 0; break;
      case 5: r = n === v; break;
      case 6: r = n === v && z === 0; break;
      default: r = true;
    }
    return (c & 1) && c !== 15 ? !r : r;
  }

  // Runs until the budget is spent or a system call stops it. Returns 'budget', 'stop' or throws Fault.
  P.cpu = function (budget) {
    var R = this.R, V = this.V, dec = this.dec, OP = dec.op, A = dec.a, B = dec.b, C = dec.c, D = dec.d;
    var P8 = this.P8, P32 = this.P32, OKp = this.OK, self = this;
    var ip = this.ip, nIns = this.insns, fn = this.fl.n, fz = this.fl.z, fc = this.fl.c, fv = this.fl.v;
    var ncode = OP.length, cb = this.codeBase;
    var stopped = false;
    function ea64(i) {       // effective address of a load / store (also does the pre / post index write back)
      var rn = B[i] * 2, m = D[i] & 15, base = R[rn], off = C[i];
      if (m === 0) return base + off;
      if (m === 1) { var e1 = base + off; R[rn] = e1; return e1; }
      if (m === 2) { R[rn] = base + off; return base; }
      var x = D[i] >> 4, opt = x & 7, sh = (x >> 3) & 1, rm = off, lo = R[2 * rm], hi = R[2 * rm + 1], sz = self._szOf(OP[i]);
      switch (opt) {
        case 2: hi = 0; break;                       // uxtw
        case 6: hi = (lo & 0x80000000) ? 0xffffffff : 0; break;   // sxtw
        default: break;                              // lsl / sxtx: 64 bit
      }
      if (sh && sz) { shiftLeft64(lo, hi, sz); lo = M0; hi = M1; }
      return base + lo + (hi ? hi * 4294967296 : 0);
    }
    function fail(msg) { self.ip = ip; self.insns = nIns; self.fl.n = fn; self.fl.z = fz; self.fl.c = fc; self.fl.v = fv; throw new Fault(msg); }
    function chk(ea) { if (ea < 0 || ea > 0xffffffff) fail('address out of range ' + ea); }
    try {
      while (budget > 0) {
        if (ip >= ncode || ip < 0) fail('pc outside the code segment');
        budget--; nIns++;
        var o = OP[ip], a, b, c, d;
        switch (o) {
          case 1: ip++; break;     // NOP
          case 2: a = A[ip] * 2; R[a] = C[ip]; R[a + 1] = D[ip]; ip++; break;       // ADR
          case 3: a = A[ip] * 2; R[a] = C[ip]; R[a + 1] = D[ip]; ip++; break;       // MOVI
          case 4: {                                                                   // MOVK
            a = A[ip] * 2; d = D[ip]; var hw = d & 0xff, imm = C[ip];
            if (hw < 32) { R[a] = ((R[a] & ~(0xffff << hw)) | (imm << hw)) >>> 0; }
            else { R[a + 1] = ((R[a + 1] & ~(0xffff << (hw - 32))) | (imm << (hw - 32))) >>> 0; }
            if (!(d & 0x100)) R[a + 1] = 0;
            ip++; break;
          }
          // ---- add / sub immediate
          case 5: { a = A[ip] * 2; b = B[ip] * 2; var s = R[b] + C[ip]; R[a + 1] = (R[b + 1] + (s > 0xffffffff ? 1 : 0)) >>> 0; R[a] = s >>> 0; ip++; break; }   // ADDI64
          case 6: { a = A[ip] * 2; b = B[ip] * 2; var l = R[b], im = C[ip], r = l - im; R[a + 1] = (R[b + 1] - (r < 0 ? 1 : 0)) >>> 0; R[a] = r >>> 0; ip++; break; }  // SUBI64
          case 7: case 8: {          // ADDSI64 / SUBSI64
            a = A[ip] * 2; b = B[ip] * 2; var alo = R[b], ahi = R[b + 1], im = C[ip], rl, rh;
            if (o === 7) { var s2 = alo + im; rl = s2 >>> 0; var c1 = s2 > 0xffffffff ? 1 : 0, s3 = ahi + c1; rh = s3 >>> 0; fc = s3 > 0xffffffff ? 1 : 0; fv = ((~ahi & (ahi ^ rh)) >>> 31) & 1; }
            else { var s2 = alo - im; rl = s2 >>> 0; var br = s2 < 0 ? 1 : 0; rh = (ahi - br) >>> 0; fc = (ahi >= br) ? 1 : 0; fv = (((ahi ^ 0) & (ahi ^ rh)) >>> 31) & 1; }
            fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 9: { a = A[ip] * 2; b = B[ip] * 2; R[a] = (R[b] + C[ip]) >>> 0; R[a + 1] = 0; ip++; break; }          // ADDI32
          case 10: { a = A[ip] * 2; b = B[ip] * 2; R[a] = (R[b] - C[ip]) >>> 0; R[a + 1] = 0; ip++; break; }        // SUBI32
          case 11: case 12: {        // ADDSI32 / SUBSI32
            a = A[ip] * 2; b = B[ip] * 2; var x = R[b], im = C[ip], rl;
            if (o === 11) { var s2 = x + im; rl = s2 >>> 0; fc = s2 > 0xffffffff ? 1 : 0; fv = (((x ^ rl) & (im ^ rl)) >>> 31) & 1; }
            else { var s2 = x - im; rl = s2 >>> 0; fc = x >= im ? 1 : 0; fv = (((x ^ im) & (x ^ rl)) >>> 31) & 1; }
            fn = rl >>> 31; fz = rl === 0 ? 1 : 0; R[a] = rl; R[a + 1] = 0; ip++; break;
          }
          // ---- add / sub register (shifted or extended)
          case 13: case 14: case 15: case 16: {   // ADDR64 SUBR64 ADDSR64 SUBSR64
            a = A[ip] * 2; b = B[ip] * 2; d = D[ip];
            var mlo, mhi;
            if (d === 0) { mlo = R[2 * C[ip]]; mhi = R[2 * C[ip] + 1]; } else { op2(R, C[ip], d, true); mlo = M0; mhi = M1; }
            var alo = R[b], ahi = R[b + 1], rl, rh;
            if (o === 13 || o === 15) {
              var s2 = alo + mlo; rl = s2 >>> 0; var s3 = ahi + mhi + (s2 > 0xffffffff ? 1 : 0); rh = s3 >>> 0;
              if (o === 15) { fc = s3 > 0xffffffff ? 1 : 0; fv = ((~(ahi ^ mhi) & (ahi ^ rh)) >>> 31) & 1; fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; }
            } else {
              var s2 = alo - mlo; rl = s2 >>> 0; var br = s2 < 0 ? 1 : 0; var s3 = ahi - mhi - br; rh = s3 >>> 0;
              if (o === 16) { fc = s3 >= 0 ? 1 : 0; fv = (((ahi ^ mhi) & (ahi ^ rh)) >>> 31) & 1; fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; }
            }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 17: case 18: case 19: case 20: {   // ADDR32 SUBR32 ADDSR32 SUBSR32
            a = A[ip] * 2; b = B[ip] * 2; d = D[ip];
            var mlo;
            if (d === 0) mlo = R[2 * C[ip]]; else { op2(R, C[ip], d, false); mlo = M0; }
            var x = R[b], rl;
            if (o === 17 || o === 19) { var s2 = x + mlo; rl = s2 >>> 0; if (o === 19) { fc = s2 > 0xffffffff ? 1 : 0; fv = ((~(x ^ mlo) & (x ^ rl)) >>> 31) & 1; fn = rl >>> 31; fz = rl === 0 ? 1 : 0; } }
            else { var s2 = x - mlo; rl = s2 >>> 0; if (o === 20) { fc = x >= mlo ? 1 : 0; fv = (((x ^ mlo) & (x ^ rl)) >>> 31) & 1; fn = rl >>> 31; fz = rl === 0 ? 1 : 0; } }
            R[a] = rl; R[a + 1] = 0; ip++; break;
          }
          // ---- logical register
          case 21: case 22: case 23: case 24: {   // AND64 ORR64 EOR64 ANDS64
            a = A[ip] * 2; b = B[ip] * 2; d = D[ip];
            var mlo, mhi;
            if (d === 0) { mlo = R[2 * C[ip]]; mhi = R[2 * C[ip] + 1]; } else { op2(R, C[ip], d, true); mlo = M0; mhi = M1; }
            var rl, rh;
            if (o === 22) { rl = R[b] | mlo; rh = R[b + 1] | mhi; } else if (o === 23) { rl = R[b] ^ mlo; rh = R[b + 1] ^ mhi; } else { rl = R[b] & mlo; rh = R[b + 1] & mhi; }
            rl >>>= 0; rh >>>= 0;
            if (o === 24) { fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; fc = 0; fv = 0; }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 25: case 26: case 27: case 28: {   // AND32 ORR32 EOR32 ANDS32
            a = A[ip] * 2; b = B[ip] * 2; d = D[ip];
            var mlo;
            if (d === 0) mlo = R[2 * C[ip]]; else { op2(R, C[ip], d, false); mlo = M0; }
            var rl = o === 26 ? R[b] | mlo : o === 27 ? R[b] ^ mlo : R[b] & mlo; rl >>>= 0;
            if (o === 28) { fn = rl >>> 31; fz = rl === 0 ? 1 : 0; fc = 0; fv = 0; }
            R[a] = rl; R[a + 1] = 0; ip++; break;
          }
          case 29: case 30: case 31: case 32: {   // ANDI64 ORRI64 EORI64 ANDSI64
            a = A[ip] * 2; b = B[ip] * 2; c = C[ip]; d = D[ip];
            var rl, rh;
            if (o === 30) { rl = R[b] | c; rh = R[b + 1] | d; } else if (o === 31) { rl = R[b] ^ c; rh = R[b + 1] ^ d; } else { rl = R[b] & c; rh = R[b + 1] & d; }
            rl >>>= 0; rh >>>= 0;
            if (o === 32) { fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; fc = 0; fv = 0; }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 33: case 34: case 35: case 36: {   // ANDI32 ORRI32 EORI32 ANDSI32
            a = A[ip] * 2; b = B[ip] * 2; c = C[ip];
            var rl = o === 34 ? R[b] | c : o === 35 ? R[b] ^ c : R[b] & c; rl >>>= 0;
            if (o === 36) { fn = rl >>> 31; fz = rl === 0 ? 1 : 0; fc = 0; fv = 0; }
            R[a] = rl; R[a + 1] = 0; ip++; break;
          }
          // ---- bitfield moves
          case 37: case 38: case 39: case 40: case 41: case 42: {  // UBFM64 SBFM64 BFM64 UBFM32 SBFM32 BFM32
            a = A[ip] * 2; b = B[ip] * 2; var immr = C[ip], imms = D[ip], is64 = o < 40, size = is64 ? 64 : 32;
            var sl = R[b], sh = is64 ? R[b + 1] : 0, kind = (o - 37) % 3;     // 0 ubfm, 1 sbfm, 2 bfm
            var width, rl, rh;
            if (imms >= immr) {     // extract: field of (imms - immr + 1) bits from immr, placed at bit 0
              width = imms - immr + 1;
              shiftRight64(sl, sh, immr, false); var el = M0, eh = M1;
              if (width < 32) { el = (el & ((1 << width) - 1)) >>> 0; eh = 0; } else if (width === 32) { eh = 0; } else if (width < 64) { eh = (eh & ((1 << (width - 32)) - 1)) >>> 0; }
              if (kind === 0) { rl = el; rh = eh; }
              else if (kind === 1) {   // sign extend from bit width - 1 up to the size
                var ln = el, hn = eh;
                if (width < 32) { var sg = (ln >>> (width - 1)) & 1; if (sg) { ln = (ln | ~((1 << width) - 1)) >>> 0; hn = 0xffffffff; } }
                else if (width === 32) { if (ln >>> 31) hn = 0xffffffff; }
                else if (width < 64) { if ((hn >>> (width - 33)) & 1) hn = (hn | ~((1 << (width - 32)) - 1)) >>> 0; }
                rl = ln; rh = is64 ? hn : 0;
                if (!is64) { rh = 0; }
              } else {                 // bfm: insert the field at bit 0 into the destination
                var dl = R[a], dh = is64 ? R[a + 1] : 0, ml, mh;
                if (width < 32) { ml = ((1 << width) - 1) >>> 0; mh = 0; if (width === 0) ml = 0; } else if (width === 32) { ml = 0xffffffff; mh = 0; } else { ml = 0xffffffff; mh = width === 64 ? 0xffffffff : (((1 << (width - 32)) - 1) >>> 0); }
                rl = ((dl & ~ml) | (el & ml)) >>> 0; rh = ((dh & ~mh) | (eh & mh)) >>> 0;
              }
            } else {                // insert: low (imms + 1) bits of the source go to position size - immr
              width = imms + 1; var lsb = size - immr;
              var fl2 = width < 32 ? (sl & ((1 << width) - 1)) >>> 0 : sl, fh2 = width <= 32 ? 0 : (width < 64 ? (sh & ((1 << (width - 32)) - 1)) >>> 0 : sh);
              shiftLeft64(fl2, fh2, lsb); var pl = M0, ph = M1;
              if (kind === 0) { rl = pl; rh = ph; }
              else if (kind === 1) {
                // sign bit of the field is bit (width - 1) of the source; everything above the field gets it
                var sg = width <= 32 ? (sl >>> (width - 1)) & 1 : (sh >>> (width - 33)) & 1;
                var tl = pl, th = ph;
                if (sg) { // set all bits above lsb + width - 1
                  var top = lsb + width;
                  if (top < 32) tl = (tl | ~((1 << top) - 1)) >>> 0; if (top < 64) th = top <= 32 ? 0xffffffff : ((th | ~((1 << (top - 32)) - 1)) >>> 0);
                }
                rl = tl >>> 0; rh = th >>> 0;
              } else {
                var dl = R[a], dh = is64 ? R[a + 1] : 0, ml, mh;
                shiftLeft64(width < 32 ? ((1 << width) - 1) >>> 0 : 0xffffffff, width <= 32 ? 0 : (width < 64 ? (((1 << (width - 32)) - 1) >>> 0) : 0xffffffff), lsb); ml = M0; mh = M1;
                rl = ((dl & ~ml) | (pl & ml)) >>> 0; rh = ((dh & ~mh) | (ph & mh)) >>> 0;
              }
            }
            if (!is64) rh = 0;
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          // ---- variable shifts
          case 43: case 44: case 45: case 46: {   // LSLV64 LSRV64 ASRV64 RORV64
            a = A[ip] * 2; b = B[ip] * 2; var amt = R[2 * C[ip]] & 63, xl = R[b], xh = R[b + 1];
            if (o === 43) shiftLeft64(xl, xh, amt); else if (o === 44) shiftRight64(xl, xh, amt, false); else if (o === 45) shiftRight64(xl, xh, amt, true); else rotRight64(xl, xh, amt);
            R[a] = M0; R[a + 1] = M1; ip++; break;
          }
          case 47: case 48: case 49: case 50: {   // LSLV32 LSRV32 ASRV32 RORV32
            a = A[ip] * 2; b = B[ip] * 2; var amt = R[2 * C[ip]] & 31, x = R[b], rl;
            rl = o === 47 ? x << amt : o === 48 ? x >>> amt : o === 49 ? (x | 0) >> amt : ((x >>> amt) | (x << ((32 - amt) & 31)));
            R[a] = rl >>> 0; R[a + 1] = 0; ip++; break;
          }
          // ---- multiply / divide
          case 51: case 52: {   // MADD64 MSUB64
            a = A[ip] * 2; b = B[ip] * 2; var m = C[ip] * 2, xl = R[b], xh = R[b + 1], yl = R[m], yh = R[m + 1], ra = D[ip] * 2;
            var pl = Math.imul(xl, yl) >>> 0, ph = (mulhiU32(xl, yl) + Math.imul(xl, yh) + Math.imul(xh, yl)) >>> 0, rl, rh;
            if (o === 51) { var s2 = R[ra] + pl; rl = s2 >>> 0; rh = (R[ra + 1] + ph + (s2 > 0xffffffff ? 1 : 0)) >>> 0; }
            else { var s2 = R[ra] - pl; rl = s2 >>> 0; rh = (R[ra + 1] - ph - (s2 < 0 ? 1 : 0)) >>> 0; }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 53: case 54: {   // MADD32 MSUB32
            a = A[ip] * 2; b = B[ip] * 2; var pl = Math.imul(R[b], R[C[ip] * 2]) >>> 0, ra = D[ip] * 2;
            R[a] = (o === 53 ? R[ra] + pl : R[ra] - pl) >>> 0; R[a + 1] = 0; ip++; break;
          }
          case 55: case 56: {   // SMULH UMULH
            a = A[ip] * 2; b = B[ip] * 2; var m = C[ip] * 2, xl = R[b], xh = R[b + 1], yl = R[m], yh = R[m + 1];
            var X = toBig(xl, xh), Y = toBig(yl, yh);
            if (o === 55) { X = BigInt.asIntN(64, X); Y = BigInt.asIntN(64, Y); }
            var pr = BigInt.asUintN(64, (X * Y) >> 64n);
            R[a] = Number(pr & 0xffffffffn); R[a + 1] = Number(pr >> 32n); ip++; break;
          }
          case 57: case 58: {   // SDIV64 UDIV64
            a = A[ip] * 2; b = B[ip] * 2; var m = C[ip] * 2, xl = R[b], xh = R[b + 1], yl = R[m], yh = R[m + 1], rl, rh;
            if (yl === 0 && yh === 0) { rl = 0; rh = 0; }
            else if (o === 58 && xh === 0 && yh === 0) { rl = Math.floor(xl / yl) >>> 0; rh = 0; }
            else if (o === 57 && (xh === 0 || xh === 0xffffffff) && (yh === 0 || yh === 0xffffffff) && ((xh === 0) === (xl < 0x80000000)) && ((yh === 0) === (yl < 0x80000000))) {
              var xs = xh ? xl - 4294967296 : xl, ys = yh ? yl - 4294967296 : yl, q = Math.trunc(xs / ys);
              rl = q >>> 0; rh = q < 0 ? 0xffffffff : 0;
              if (q > 2147483647 || q < -2147483648) { var qb = BigInt.asUintN(64, BigInt(q)); rl = Number(qb & 0xffffffffn); rh = Number(qb >> 32n); }
            } else {
              var X = toBig(xl, xh), Y = toBig(yl, yh);
              if (o === 57) { X = BigInt.asIntN(64, X); Y = BigInt.asIntN(64, Y); }
              var q = BigInt.asUintN(64, X / Y);
              rl = Number(q & 0xffffffffn); rh = Number(q >> 32n);
            }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 59: case 60: {   // SDIV32 UDIV32
            a = A[ip] * 2; b = B[ip] * 2; var x = R[b], y = R[C[ip] * 2], rl;
            if (y === 0) rl = 0; else if (o === 60) rl = Math.floor(x / y) >>> 0; else { var xs = x | 0, ys = y | 0; rl = (xs === -2147483648 && ys === -1) ? 0x80000000 : (Math.trunc(xs / ys) >>> 0); }
            R[a] = rl; R[a + 1] = 0; ip++; break;
          }
          // ---- conditional select
          case 61: case 62: case 63: case 64: {   // CSEL64 CSINC64 CSINV64 CSNEG64
            a = A[ip] * 2; b = B[ip] * 2; var m = C[ip] * 2, rl, rh;
            if (condHolds(D[ip], fn, fz, fc, fv)) { rl = R[b]; rh = R[b + 1]; }
            else {
              var yl = R[m], yh = R[m + 1];
              if (o === 61) { rl = yl; rh = yh; }
              else if (o === 62) { var s2 = yl + 1; rl = s2 >>> 0; rh = (yh + (s2 > 0xffffffff ? 1 : 0)) >>> 0; }
              else if (o === 63) { rl = ~yl >>> 0; rh = ~yh >>> 0; }
              else { var nl = (~yl >>> 0), s2 = nl + 1; rl = s2 >>> 0; rh = ((~yh >>> 0) + (s2 > 0xffffffff ? 1 : 0)) >>> 0; }
            }
            R[a] = rl; R[a + 1] = rh; ip++; break;
          }
          case 65: case 66: case 67: case 68: {   // CSEL32 CSINC32 CSINV32 CSNEG32
            a = A[ip] * 2; b = B[ip] * 2; var m = C[ip] * 2, rl;
            if (condHolds(D[ip], fn, fz, fc, fv)) rl = R[b];
            else { var y = R[m]; rl = o === 65 ? y : o === 66 ? y + 1 : o === 67 ? ~y : -y; }
            R[a] = rl >>> 0; R[a + 1] = 0; ip++; break;
          }
          // ---- conditional compare
          case 69: case 70: case 71: case 72: case 73: case 74: case 75: case 76: {
            // CCMP64 CCMN64 CCMP32 CCMN32 CCMPI64 CCMNI64 CCMPI32 CCMNI32: a = rn, b = rm or imm5, c = cond, d = nzcv
            if (condHolds(C[ip], fn, fz, fc, fv)) {
              var is64 = (o === 69 || o === 70 || o === 73 || o === 74), isImm = o >= 73, isSub = (o === 69 || o === 71 || o === 73 || o === 75);
              var rn2 = A[ip] * 2, xl = R[rn2], xh = is64 ? R[rn2 + 1] : 0, yl, yh;
              if (isImm) { yl = B[ip]; yh = 0; } else { yl = R[B[ip] * 2]; yh = is64 ? R[B[ip] * 2 + 1] : 0; }
              var rl, rh;
              if (isSub) {
                var s2 = xl - yl, br = s2 < 0 ? 1 : 0; rl = s2 >>> 0; var s3 = xh - yh - br; rh = s3 >>> 0;
                if (is64) { fc = s3 >= 0 ? 1 : 0; fv = (((xh ^ yh) & (xh ^ rh)) >>> 31) & 1; fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; }
                else { fc = xl >= yl ? 1 : 0; fv = (((xl ^ yl) & (xl ^ rl)) >>> 31) & 1; fn = rl >>> 31; fz = rl === 0 ? 1 : 0; }
              } else {
                var s2 = xl + yl; rl = s2 >>> 0; var s3 = xh + yh + (s2 > 0xffffffff ? 1 : 0); rh = s3 >>> 0;
                if (is64) { fc = s3 > 0xffffffff ? 1 : 0; fv = ((~(xh ^ yh) & (xh ^ rh)) >>> 31) & 1; fn = rh >>> 31; fz = (rl | rh) === 0 ? 1 : 0; }
                else { fc = s2 > 0xffffffff ? 1 : 0; fv = ((~(xl ^ yl) & (xl ^ rl)) >>> 31) & 1; fn = rl >>> 31; fz = rl === 0 ? 1 : 0; }
              }
            } else { var nz = D[ip]; fn = (nz >> 3) & 1; fz = (nz >> 2) & 1; fc = (nz >> 1) & 1; fv = nz & 1; }
            ip++; break;
          }
          // ---- branches
          case 77: ip = C[ip]; break;                                          // B
          case 78: R[60] = D[ip] >>> 0; R[61] = 0; ip = C[ip]; break;           // BL (x30 = word 60,61)
          case 79: case 80: case 81: {                                          // BR BLR RET
            b = B[ip] * 2; var tl = R[b], th = R[b + 1];
            if (o === 80) { R[60] = D[ip] >>> 0; R[61] = 0; }
            if (th !== 0 || (tl & 3) || tl < cb) fail('branch to ' + tl.toString(16));
            ip = (tl - cb) >>> 2; break;
          }
          case 82:                                                              // BCOND
            if (condHolds(A[ip], fn, fz, fc, fv)) ip = C[ip]; else ip++; break;
          case 83: a = A[ip] * 2; if ((R[a] | R[a + 1]) === 0) ip = C[ip]; else ip++; break;    // CBZ64
          case 84: a = A[ip] * 2; if ((R[a] | R[a + 1]) !== 0) ip = C[ip]; else ip++; break;    // CBNZ64
          case 85: a = A[ip] * 2; if (R[a] === 0) ip = C[ip]; else ip++; break;                 // CBZ32
          case 86: a = A[ip] * 2; if (R[a] !== 0) ip = C[ip]; else ip++; break;                 // CBNZ32
          case 87: case 88: {                                                    // TBZ TBNZ
            a = A[ip] * 2; var bit = B[ip], v = bit < 32 ? (R[a] >>> bit) & 1 : (R[a + 1] >>> (bit - 32)) & 1;
            if ((v === 0) === (o === 87)) ip = C[ip]; else ip++; break;
          }
          case 89: {                                                             // SVC
            self.ip = ip + 1; self.insns = nIns; self.fl.n = fn; self.fl.z = fz; self.fl.c = fc; self.fl.v = fv;
            var r = self.syscall(ip);
            ip = self.ip; nIns = self.insns;
            if (r === 'stop') { stopped = true; budget = 0; }
            break;
          }
          case 90: fail('brk #' + C[ip] + ': the program stopped with its error exit');
          // ---- loads and stores
          case 91: case 92: case 93: case 94: case 95: case 96: case 97: case 98: case 99: {
            // LD8 LD16 LD32 LD64 LDS8_64 LDS8_32 LDS16_64 LDS16_32 LDS32_64
            a = A[ip] * 2; var ea = ea64(ip), pg, off, lo, hi = 0;
            if (ea < 0 || ea > 0xffffffff) chk(ea);
            pg = P8[ea >>> 12]; if (pg === undefined) pg = self.page(ea);
            off = ea & 4095;
            switch (o) {
              case 91: lo = pg[off]; break;
              case 92: { var v2 = self.readBytes(ea, 2); lo = v2[0] | v2[1] << 8; break; }
              case 93: if ((off & 3) === 0) lo = P32[ea >>> 12][off >> 2]; else lo = self.rd32(ea); break;
              case 94: if ((off & 7) === 0) { var p32 = P32[ea >>> 12], q = off >> 2; lo = p32[q]; hi = p32[q + 1]; } else { lo = self.rd32(ea); hi = self.rd32(ea + 4); } break;
              case 95: lo = pg[off]; if (lo & 0x80) { lo = (lo | 0xffffff00) >>> 0; hi = 0xffffffff; } break;
              case 96: lo = pg[off]; if (lo & 0x80) lo = (lo | 0xffffff00) >>> 0; break;
              case 97: { var v16 = self.readBytes(ea, 2); lo = v16[0] | v16[1] << 8; if (lo & 0x8000) { lo = (lo | 0xffff0000) >>> 0; hi = 0xffffffff; } break; }
              case 98: { var v16 = self.readBytes(ea, 2); lo = v16[0] | v16[1] << 8; if (lo & 0x8000) lo = (lo | 0xffff0000) >>> 0; break; }
              default: lo = self.rd32(ea); if (lo & 0x80000000) hi = 0xffffffff; break;
            }
            R[a] = lo; R[a + 1] = hi >>> 0; ip++; break;
          }
          case 100: case 101: case 102: case 103: {          // ST8 ST16 ST32 ST64
            a = A[ip] * 2; var ea = ea64(ip);
            if (ea < 0 || ea > 0xffffffff) chk(ea);
            var pg = P8[ea >>> 12]; if (pg === undefined) pg = self.page(ea);
            var off = ea & 4095;
            if (o === 100) pg[off] = R[a];
            else if (o === 101) { self.writeBytes(ea, new Uint8Array([R[a] & 255, (R[a] >>> 8) & 255])); }
            else if (o === 102) { if ((off & 3) === 0) P32[ea >>> 12][off >> 2] = R[a]; else self.wr32(ea, R[a]); }
            else { if ((off & 7) === 0) { var p32 = P32[ea >>> 12], q = off >> 2; p32[q] = R[a]; p32[q + 1] = R[a + 1]; } else { self.wr32(ea, R[a]); self.wr32(ea + 4, R[a + 1]); } }
            ip++; break;
          }
          case 104: case 105: case 106: case 107: case 108: {      // LDP64 STP64 LDP32 STP32 LDPSW
            a = A[ip] * 2; var t2 = (D[ip] >> 4) * 2, ea = ea64(ip);
            if (ea < 0 || ea > 0xffffffff) chk(ea);
            if (o === 104) {
              var off = ea & 4095;
              if ((off & 7) === 0 && off <= 4080) { var p32 = P32[ea >>> 12]; if (p32 === undefined) { self.page(ea); p32 = P32[ea >>> 12]; } var q = off >> 2; R[a] = p32[q]; R[a + 1] = p32[q + 1]; R[t2] = p32[q + 2]; R[t2 + 1] = p32[q + 3]; }
              else { var l0 = self.rd32(ea), h0 = self.rd32(ea + 4), l1 = self.rd32(ea + 8), h1 = self.rd32(ea + 12); R[a] = l0; R[a + 1] = h0; R[t2] = l1; R[t2 + 1] = h1; }
            } else if (o === 105) {
              var off = ea & 4095;
              if ((off & 7) === 0 && off <= 4080) { var p32 = P32[ea >>> 12]; if (p32 === undefined) { self.page(ea); p32 = P32[ea >>> 12]; } var q = off >> 2; p32[q] = R[a]; p32[q + 1] = R[a + 1]; p32[q + 2] = R[t2]; p32[q + 3] = R[t2 + 1]; }
              else { self.wr32(ea, R[a]); self.wr32(ea + 4, R[a + 1]); self.wr32(ea + 8, R[t2]); self.wr32(ea + 12, R[t2 + 1]); }
            } else if (o === 106) { var l0 = self.rd32(ea), l1 = self.rd32(ea + 4); R[a] = l0; R[a + 1] = 0; R[t2] = l1; R[t2 + 1] = 0; }
            else if (o === 107) { self.wr32(ea, R[a]); self.wr32(ea + 4, R[t2]); }
            else { var l0 = self.rd32(ea), l1 = self.rd32(ea + 4); R[a] = l0; R[a + 1] = l0 >>> 31 ? 0xffffffff : 0; R[t2] = l1; R[t2 + 1] = l1 >>> 31 ? 0xffffffff : 0; }
            ip++; break;
          }
          case 109: case 110: {         // LDQ STQ
            a = A[ip] * 4; var ea = ea64(ip);
            if (ea < 0 || ea > 0xffffffff) chk(ea);
            if ((ea & 15) === 0) {
              var p32 = P32[ea >>> 12]; if (p32 === undefined) { self.page(ea); p32 = P32[ea >>> 12]; }
              var q = (ea & 4095) >> 2;
              if (o === 109) { V[a] = p32[q]; V[a + 1] = p32[q + 1]; V[a + 2] = p32[q + 2]; V[a + 3] = p32[q + 3]; } else { p32[q] = V[a]; p32[q + 1] = V[a + 1]; p32[q + 2] = V[a + 2]; p32[q + 3] = V[a + 3]; }
            } else if (o === 109) { for (var j = 0; j < 4; j++) V[a + j] = self.rd32(ea + 4 * j); } else { for (var j = 0; j < 4; j++) self.wr32(ea + 4 * j, V[a + j]); }
            ip++; break;
          }
          case 111: case 112: {         // LDD STD (64 bit vector register part)
            a = A[ip] * 4; var ea = ea64(ip);
            if (o === 111) { V[a] = self.rd32(ea); V[a + 1] = self.rd32(ea + 4); V[a + 2] = 0; V[a + 3] = 0; } else { self.wr32(ea, V[a]); self.wr32(ea + 4, V[a + 1]); }
            ip++; break;
          }
          case 113: case 114: {         // LDS STS (32 bit)
            a = A[ip] * 4; var ea = ea64(ip);
            if (o === 113) { V[a] = self.rd32(ea); V[a + 1] = 0; V[a + 2] = 0; V[a + 3] = 0; } else self.wr32(ea, V[a]);
            ip++; break;
          }
          case 115: case 116: {         // LDPQ STPQ
            a = A[ip] * 4; var t2 = (D[ip] >> 4) * 4, ea = ea64(ip);
            if (o === 115) { for (var j = 0; j < 4; j++) { V[a + j] = self.rd32(ea + 4 * j); V[t2 + j] = self.rd32(ea + 16 + 4 * j); } }
            else { for (var j = 0; j < 4; j++) { self.wr32(ea + 4 * j, V[a + j]); self.wr32(ea + 16 + 4 * j, V[t2 + j]); } }
            ip++; break;
          }
          case 117: a = A[ip] * 4; V[a] = C[ip]; V[a + 1] = D[ip]; V[a + 2] = C[ip]; V[a + 3] = D[ip]; ip++; break;    // MOVIV (movi vD.2d)
          default: fail('instruction not supported: ' + (self.dec.op[ip] ? 'op ' + o : 'word ' + (self.codeWord(ip)).toString(16)));
        }
      }
    } catch (ex) {
      this.ip = ip; this.insns = nIns; this.fl.n = fn; this.fl.z = fz; this.fl.c = fc; this.fl.v = fv;
      throw ex;
    }
    this.insns = nIns; this.fl.n = fn; this.fl.z = fz; this.fl.c = fc; this.fl.v = fv;
    if (!stopped) this.ip = ip;
    return stopped ? 'stop' : 'budget';
  };
  P.codeWord = function (ip) { return this.rd32(this.codeBase + ip * 4); };
  P._szOf = function (o) { return (o === 91 || o === 95 || o === 96 || o === 100) ? 0 : (o === 92 || o === 97 || o === 98 || o === 101) ? 1 : (o === 93 || o === 99 || o === 102) ? 2 : (o === 94 || o === 103) ? 3 : (o === 109 || o === 110) ? 4 : 3; };

  // ---- system calls --------------------------------------------------------------------------------------------------------------------
  var SYSCALLS = {
    23: 'dup', 35: 'unlinkat', 38: 'renameat', 56: 'openat', 57: 'close', 62: 'lseek', 63: 'read', 64: 'write', 65: 'readv', 66: 'writev', 73: 'ppoll', 82: 'fsync',
    93: 'exit', 94: 'exit_group', 101: 'nanosleep', 113: 'clock_gettime', 169: 'gettimeofday', 198: 'socket', 200: 'bind', 201: 'listen', 202: 'accept',
    204: 'getsockname', 206: 'sendto', 207: 'recvfrom', 208: 'setsockopt', 210: 'shutdown', 214: 'brk', 215: 'munmap', 222: 'mmap', 226: 'mprotect', 242: 'accept4', 278: 'getrandom'
  };
  var U64MAX = 0xffffffffffffffffn;
  function dword(R, r) { return R[2 * r] + R[2 * r + 1] * 4294967296; }     // a 64 bit register as a number (exact below 2^53); addresses and sizes are small
  function signedArg(R, r) { var hi = R[2 * r + 1]; return (hi | 0) * 4294967296 + R[2 * r]; }
  var errAccept = 'accept_blocked';

  P.syscall = function (svcIp) {
    var R = this.R, nr = R[16], name = SYSCALLS[nr], args = [], i, ret;
    for (i = 0; i < 6; i++) args.push(R[2 * i]);       // low halves are enough for fds, addresses, sizes (all below 4 GB)
    var fn = name && this['sys_' + name];
    if (!fn) { ret = -ENOSYS; name = name || 'nr' + nr; }
    else {
      try { ret = fn.apply(this, args.concat([signedArg(R, 0), signedArg(R, 1), signedArg(R, 2), signedArg(R, 3), signedArg(R, 4), signedArg(R, 5)])); }
      catch (e) { if (e instanceof Fault) ret = -EFAULT; else throw e; }
    }
    if (ret === 'blocked') { this.ip = svcIp; this.insns--; this.reason = errAccept; this.state = 'waiting'; return 'stop'; }
    if (this.state === 'exited') { return 'stop'; }
    if (this.syscallLog) this.syscallLog.push([name, args.slice(0, 3), ret]);
    // negative results are error numbers; write as 64 bit
    if (ret < 0) { var rb = BigInt.asUintN(64, BigInt(ret)); R[0] = Number(rb & 0xffffffffn); R[1] = Number(rb >> 32n); }
    else { R[0] = ret % 4294967296; R[1] = Math.floor(ret / 4294967296); }
    return 'go';
  };

  P.sys_exit = function (code) { this.exitCode = code & 255; this.state = 'exited'; this.reason = 'exit'; return 0; };
  P.sys_exit_group = P.sys_exit;
  P.sys_socket = function (domain, typ) {
    if (domain !== 2 || (typ & 15) !== 1) return -EINVAL;
    var fd = this.nextFd++; this.fds.set(fd, { kind: 'listener', port: null, listening: false }); return fd;
  };
  P.sys_setsockopt = function (fd) { return this.fds.has(fd) ? 0 : -EBADF; };
  P.sys_bind = function (fd, addr, alen) {
    var ent = this.fds.get(fd); if (!ent) return -EBADF; if (alen < 8) return -EINVAL;
    var b = this.readBytes(addr, 4), family = b[0] | b[1] << 8, port = b[2] << 8 | b[3];
    if (family !== 2) return -EINVAL;
    ent.port = port; this.port = port; return 0;
  };
  P.sys_listen = function (fd) { var ent = this.fds.get(fd); if (!ent || ent.kind !== 'listener') return -EBADF; ent.listening = true; return 0; };
  P.sys_accept = function (fd) {
    var ent = this.fds.get(fd);
    if (!ent || ent.kind !== 'listener' || !ent.listening) return -EINVAL;
    if (!this.queue.length) return 'blocked';
    var conn = { request: this.queue.shift(), sent: 0, chunks: [], closed: false };
    this.conns.push(conn);
    var nfd = this.nextFd++; this.fds.set(nfd, { kind: 'conn', conn: conn }); return nfd;
  };
  P.sys_accept4 = P.sys_accept;
  P.sys_read = function (fd, buf, count) {
    var f = this.openFiles.get(fd);
    if (f) { var n = Math.max(0, Math.min(count, f.data.length - f.pos)); this.writeBytes(buf, f.data.subarray(f.pos, f.pos + n)); f.pos += n; return n; }
    var ent = this.fds.get(fd);
    if (!ent) return -EBADF;
    if (ent.kind !== 'conn') return fd > 2 ? -EINVAL : 0;
    var c = ent.conn, chunk = c.request.subarray(c.sent, c.sent + count);
    this.writeBytes(buf, chunk); c.sent += chunk.length; return chunk.length;
  };
  P.sys_recvfrom = function (fd, buf, count) { return this.sys_read(fd, buf, count); };
  P.sys_write = function (fd, buf, count) {
    var data = this.readBytes(buf, count), f = this.openFiles.get(fd);
    if (f) {
      if (f.flags & 1024) f.pos = f.len;
      var end = f.pos + data.length;
      if (end > f.data.length) { var nd = new Uint8Array(Math.max(end, f.data.length * 2, 256)); nd.set(f.data.subarray(0, f.len)); f.data = nd; }
      f.data.set(data, f.pos); f.pos = end; if (end > f.len) f.len = end;
      this.files[f.name] = f.data.subarray(0, f.len); f.dirty = true;
      return data.length;
    }
    if (fd === 2 || fd === 1) { this.stderr.push(data); return data.length; }
    var ent = this.fds.get(fd);
    if (!ent || ent.kind !== 'conn' || ent.conn.closed) return -EBADF;
    ent.conn.chunks.push(data); return data.length;
  };
  P.sys_sendto = function (fd, buf, count) { return this.sys_write(fd, buf, count); };
  P.sys_writev = function (fd, iov, cnt) {
    var total = 0;
    for (var i = 0; i < cnt; i++) {
      var b = this.readBytes(iov + 16 * i, 16), base = (b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24) >>> 0, ln = (b[8] | b[9] << 8 | b[10] << 16 | b[11] << 24) >>> 0;
      var r = this.sys_write(fd, base, ln); if (r < 0) return r; total += r;
    }
    return total;
  };
  P.sys_readv = function (fd, iov, cnt) {
    var total = 0;
    for (var i = 0; i < cnt; i++) {
      var b = this.readBytes(iov + 16 * i, 16), base = (b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24) >>> 0, ln = (b[8] | b[9] << 8 | b[10] << 16 | b[11] << 24) >>> 0;
      var r = this.sys_read(fd, base, ln); if (r < 0) return r; total += r; if (r < ln) break;
    }
    return total;
  };
  P.sys_shutdown = function (fd) { return this.fds.has(fd) ? 0 : -EBADF; };
  P.sys_getsockname = function (fd, addr, alenp) {
    var ent = this.fds.get(fd); if (!ent || ent.kind !== 'listener') return -EBADF;
    var p = ent.port || 0; this.writeBytes(addr, new Uint8Array([2, 0, p >> 8, p & 255, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])); this.wr32(alenp, 16); return 0;
  };
  P.sys_dup = function (fd) {
    var ent = this.fds.get(fd); if (!ent || ent.kind !== 'conn') return -EBADF;
    var n = this.nextFd++; this.fds.set(n, ent); return n;
  };
  P.sys_close = function (fd) {
    var f = this.openFiles.get(fd);
    if (f) { this.openFiles.delete(fd); return 0; }
    var ent = this.fds.get(fd);
    if (!ent) return fd <= 2 ? 0 : -EBADF;
    this.fds.delete(fd);
    if (ent.kind === 'conn') { var others = false; this.fds.forEach(function (e) { if (e === ent) others = true; }); if (!others) ent.conn.closed = true; }
    return 0;
  };
  P.sys_nanosleep = function (req) { var b = this.readBytes(req, 16), dv = new DataView(b.buffer); this.clockNs += Number(dv.getBigUint64(0, true)) * 1e9 + Number(dv.getBigUint64(8, true)); return 0; };
  P.now = function () { return this.opts.fixedClock === false ? Date.now() * 1e6 : this.clockNs; };
  P.sys_clock_gettime = function (clk, ts) {
    var ns = this.now(), s = Math.floor(ns / 1e9), n = ns - s * 1e9;
    var b = new Uint8Array(16), dv = new DataView(b.buffer); dv.setBigUint64(0, BigInt(s), true); dv.setBigUint64(8, BigInt(Math.floor(n)), true);
    this.writeBytes(ts, b); return 0;
  };
  P.sys_gettimeofday = function (tv) {
    var ns = this.now(), s = Math.floor(ns / 1e9), us = Math.floor((ns - s * 1e9) / 1000);
    var b = new Uint8Array(16), dv = new DataView(b.buffer); dv.setBigUint64(0, BigInt(s), true); dv.setBigUint64(8, BigInt(us), true); this.writeBytes(tv, b); return 0;
  };
  P.sys_ppoll = function () { return 1; };
  P.sys_getrandom = function (buf, n) {
    var d = new Uint8Array(n);
    if (this.opts.deterministicRandom) { for (var i = 0; i < n; i++) d[i] = (this.randCounter + i * 7 + 13) & 255; this.randCounter += n; }
    else if (root.crypto && root.crypto.getRandomValues) { for (var o = 0; o < n; o += 65536) root.crypto.getRandomValues(d.subarray(o, Math.min(n, o + 65536))); }
    else { var nc = typeof require === 'function' ? require('crypto') : null; if (nc) d.set(nc.randomBytes(n)); else for (var j = 0; j < n; j++) d[j] = Math.floor(Math.random() * 256); }
    this.writeBytes(buf, d); return n;
  };
  P.sys_brk = function (nw) {
    if (nw === 0 || nw < this.brkStart) return this.brkCur;
    var need = Math.ceil(nw / 0x4000) * 0x4000;
    if (need > this.brkMapped) {
      if (need - this.brkStart > 0x10000000) return this.brkCur;
      if (!this.mapRange(this.brkMapped, need - this.brkMapped, true)) return this.brkCur;
      this.brkMapped = need;
    }
    this.brkCur = nw; return nw;
  };
  P.sys_mmap = function (addr, length, prot, flags, fd, off, aS, lS) {
    if (!(flags & 0x20) || lS <= 0) return -EINVAL;      // anonymous maps only (the length is the full 64 bit register)
    var size = Math.ceil(lS / 0x4000) * 0x4000;
    var reserve = !!(flags & 0x4000) && prot === 0;
    if (reserve && size > MAX_RESERVE) return -ENOMEM;
    if (size > 0xffffffff) return -ENOMEM;
    var at = this.mmapNext; this.mmapNext += size;
    if (!this.mapRange(at, size, !reserve)) return -EFAULT;
    return at;
  };
  P.sys_mprotect = function (addr, length, prot) {
    if (addr & 0xfff) return -EINVAL;
    if (length === 0) return 0;
    var hi = addr + Math.ceil(length / 4096) * 4096, ok = false;
    for (var i = 0; i < this.mapped.length; i++) { var r = this.mapped[i]; if (addr >= r[0] && hi <= r[1]) ok = true; }
    if (!ok) return -ENOMEM;
    var lo = addr >>> 12, h = hi >>> 12;
    if (prot & 3) this.OK.fill(1, lo, h); else { this.OK.fill(0, lo, h); for (var p = lo; p < h; p++) { this.P8[p] = undefined; this.P32[p] = undefined; } }
    return 0;
  };
  P.sys_munmap = function (addr, length) {
    var hi = addr + Math.ceil(length / 0x4000) * 0x4000;
    for (var i = 0; i < this.mapped.length; i++) { var r = this.mapped[i]; if (r[0] === addr && r[1] === hi) { this.mapped.splice(i, 1); this.OK.fill(0, addr >>> 12, hi >>> 12); for (var p = addr >>> 12; p < hi >>> 12; p++) { this.P8[p] = undefined; this.P32[p] = undefined; } return 0; } }
    return -EINVAL;
  };
  // files: the store log, kept in memory (the program asks for a relative name; /proc/self/environ shows its settings)
  function cleanName(s, name) {
    if (!name || name.charAt(0) === '/' || name.indexOf('..') >= 0 || name.indexOf('/') >= 0) return null;
    return name;
  }
  P.sys_openat = function (dirfd, path, flags, mode, e1, e2, dS) {
    if (dirfd !== 0xffffff9c && dS !== -100) return -EBADF;
    var raw = this.readCStr(path, 256), p = '';
    for (var i = 0; i < raw.length; i++) p += String.fromCharCode(raw[i]);
    var data;
    if (p === '/proc/self/environ') {
      var s = ''; for (var k in this.env) s += k + '=' + this.env[k] + '\0';
      data = new Uint8Array(s.length); for (var j = 0; j < s.length; j++) data[j] = s.charCodeAt(j);
      var fd0 = this.nextFile++; this.openFiles.set(fd0, { name: null, data: data, len: data.length, pos: 0, flags: 0 }); return fd0;
    }
    if (p.charAt(0) === '/' || p.indexOf('..') >= 0) return -EACCES;
    // Opening the work folder itself (".") works on Linux: the store plugin does it once to learn that the folder number -100 is right (sys.here).
    if (p === '.' && (flags & 3) === 0) { var fdd = this.nextFile++; this.openFiles.set(fdd, { name: null, data: new Uint8Array(0), len: 0, pos: 0, flags: 0 }); return fdd; }
    var exists = Object.prototype.hasOwnProperty.call(this.files, p), acc = flags & 3;
    if (!exists) { if (!(flags & 64)) return -ENOENT; this.files[p] = new Uint8Array(0); exists = true; if (this.opts.onSync) this.opts.onSync(p, this.files[p]); }
    else if ((flags & 64) && (flags & 128)) return -17;
    var cur = this.files[p];
    if ((flags & 512) && acc !== 0) cur = this.files[p] = new Uint8Array(0);
    var fd = this.nextFile++, buf = cur.length ? cur : new Uint8Array(256);
    this.openFiles.set(fd, { name: p, data: buf, len: cur.length, pos: 0, flags: flags, dirty: false });
    return fd;
  };
  P.sys_lseek = function (fd, off, whence, e1, e2, e3, a0, oS) {
    var f = this.openFiles.get(fd); if (!f) return -EBADF;
    var np = whence === 0 ? oS : whence === 1 ? f.pos + oS : f.len + oS;
    if (np < 0) return -EINVAL; f.pos = np; return np;
  };
  P.sys_fsync = function (fd) {
    var f = this.openFiles.get(fd); if (!f) return -EBADF;
    if (f.name && this.opts.onSync && f.dirty) { this.opts.onSync(f.name, this.files[f.name]); f.dirty = false; }
    return 0;
  };
  P.sys_renameat = function (od, o, nd, n) {
    var a = String.fromCharCode.apply(null, this.readCStr(o, 256)), b = String.fromCharCode.apply(null, this.readCStr(n, 256));
    if (cleanName(0, a) === null || cleanName(0, b) === null) return -EACCES;
    if (!(a in this.files)) return -ENOENT;
    this.files[b] = this.files[a]; delete this.files[a];
    if (this.opts.onSync) { this.opts.onSync(b, this.files[b]); if (this.opts.onRemove) this.opts.onRemove(a); }
    return 0;
  };
  P.sys_unlinkat = function (dirfd, path) {
    var a = String.fromCharCode.apply(null, this.readCStr(path, 256));
    if (cleanName(0, a) === null) return -EACCES;
    if (!(a in this.files)) return -ENOENT;
    delete this.files[a]; if (this.opts.onRemove) this.opts.onRemove(a); return 0;
  };

  // ---- running -------------------------------------------------------------------------------------------------------------------------
  // start(): run the start up code until the program waits in accept() on its listening socket.
  P.start = function (cap) { this.state = 'running'; return this.runUntilBlocked(cap || 4e9); };
  P.runUntilBlocked = function (cap) {
    var left = cap;
    for (;;) {
      var step = Math.min(left, 50e6), before = this.insns;
      var r = this.cpu(step);
      left -= this.insns - before;
      if (r === 'stop') break;
      if (left <= 0) { this.reason = 'instruction_cap'; break; }
    }
    return this.reason;
  };
  // handle(requestBytes): hands one connection to the program, runs until it waits in accept() again, returns what it wrote.
  P.handle = function (request, cap) {
    if (this.state !== 'waiting') throw new Error('the program is not waiting for a request (' + this.state + ', ' + this.reason + ')');
    var before = this.conns.length;
    this.queue.push(request); this.state = 'running'; this.reason = 'running';
    this.runUntilBlocked(cap || 2e9);
    if (this.state === 'exited') throw new Error('the program exited with code ' + this.exitCode + ': ' + this.stderrText());
    if (this.reason !== errAccept) throw new Error('the program did not finish the request: ' + this.reason);
    var c = this.conns[before]; this.conns.length = 0;
    return c ? concat(c.chunks) : new Uint8Array(0);
  };
  P.stderrText = function () { var s = ''; this.stderr.forEach(function (d) { for (var i = 0; i < d.length; i++) s += String.fromCharCode(d[i]); }); return s; };

  function concat(parts) {
    var n = 0, i; for (i = 0; i < parts.length; i++) n += parts[i].length;
    var out = new Uint8Array(n), o = 0; for (i = 0; i < parts.length; i++) { out.set(parts[i], o); o += parts[i].length; }
    return out;
  }
  function utf8(s) { return typeof TextEncoder !== 'undefined' ? new TextEncoder().encode(s) : Uint8Array.from(Buffer.from(s, 'utf8')); }

  // ---- HTTP helpers --------------------------------------------------------------------------------------------------------------------
  function request(method, path, headers, body) {
    var b = body == null ? new Uint8Array(0) : (typeof body === 'string' ? utf8(body) : body);
    var head = method + ' ' + path + ' HTTP/1.1\r\nHost: localhost\r\n';
    var seen = {};
    (headers || []).forEach(function (h) {
      var k = h[0].toLowerCase();
      if (k === 'host' || k === 'content-length' || k === 'connection') return;
      head += h[0] + ': ' + h[1] + '\r\n'; seen[k] = 1;
    });
    if (b.length || method === 'POST' || method === 'PUT') head += 'Content-Length: ' + b.length + '\r\n';
    return concat([utf8(head + '\r\n'), b]);
  }
  function parseResponse(bytes) {
    var s = '', i, n = Math.min(bytes.length, 16384);
    for (i = 0; i < n; i++) s += String.fromCharCode(bytes[i]);
    var end = s.indexOf('\r\n\r\n');
    if (end < 0) return { status: 502, statusText: 'No answer', headers: [['content-type', 'text/plain']], body: utf8('the program did not answer') };
    var lines = s.slice(0, end).split('\r\n'), m = /^HTTP\/1\.[01] (\d+) ?(.*)$/.exec(lines[0]) || [0, 502, 'Bad answer'], hs = [];
    for (i = 1; i < lines.length; i++) { var c = lines[i].indexOf(':'); if (c > 0) hs.push([lines[i].slice(0, c), lines[i].slice(c + 1).trim()]); }
    return { status: +m[1], statusText: m[2], headers: hs, body: bytes.subarray(end + 4) };
  }

  var api = { Machine: Machine, Fault: Fault, request: request, parseResponse: parseResponse, OPS: OPS, decodeAll: decodeAll, utf8: utf8, concat: concat };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.NenoRun = api;
})(typeof self !== 'undefined' ? self : typeof globalThis !== 'undefined' ? globalThis : this);
