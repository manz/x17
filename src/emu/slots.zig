//! The slots of a bundle: the word-exact rules, then the decode by the head's low 5 bits.

const std = @import("std");
const isa = @import("isa");
const testing = std.testing;

const agu_zig = @import("agu.zig");
const aguXrEval = agu_zig.aguXrEval;

const blocks_zig = @import("blocks.zig");
const Pre1708 = blocks_zig.Pre1708;
const Pre1715 = blocks_zig.Pre1715;
const Pre1719 = blocks_zig.Pre1719;
const Pre1722 = blocks_zig.Pre1722;
const Pre1730 = blocks_zig.Pre1730;
const routine444 = blocks_zig.routine444;
const routine444_words = blocks_zig.routine444_words;
const sectionRead = blocks_zig.sectionRead;
const words1719 = blocks_zig.words1719;

const bundle_zig = @import("bundle.zig");
const executeBundle = bundle_zig.executeBundle;
const form_handlers = bundle_zig.form_handlers;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const num_zig = @import("num.zig");
const M24 = num_zig.M24;
const peak1800 = num_zig.peak1800;
const quarter1802 = num_zig.quarter1802;
const shiftRound = num_zig.shiftRound;
const sx16 = num_zig.sx16;
const sx16To24 = num_zig.sx16To24;
const sx24 = num_zig.sx24;
const wordsEq = num_zig.wordsEq;

const run_zig = @import("run.zig");
const runFrom = run_zig.runFrom;
const runLinear = run_zig.runLinear;

const scalar_zig = @import("scalar.zig");
const execAlu = scalar_zig.execAlu;
const execAset0b = scalar_zig.execAset0b;
const execBr = scalar_zig.execBr;
const execJmp = scalar_zig.execJmp;
const execLde = scalar_zig.execLde;
const execPar = scalar_zig.execPar;
const execPlog = scalar_zig.execPlog;
const execPtst = scalar_zig.execPtst;
const execRagu0c = scalar_zig.execRagu0c;
const execRop = scalar_zig.execRop;
const execStk = scalar_zig.execStk;
const execZmv = scalar_zig.execZmv;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

const stream_zig = @import("stream.zig");
const streamBits = stream_zig.streamBits;
const streamVlc = stream_zig.streamVlc;

const transform_zig = @import("transform.zig");
const Patch1614 = transform_zig.Patch1614;
const aac1631 = transform_zig.aac1631;
const aac1643 = transform_zig.aac1643;
const aacLoops = transform_zig.aacLoops;
const add1613 = transform_zig.add1613;
const copyLoop1676 = transform_zig.copyLoop1676;
const hi1748 = transform_zig.hi1748;
const mul1748 = transform_zig.mul1748;
const pair1748 = transform_zig.pair1748;
const patch1614 = transform_zig.patch1614;
const put1748 = transform_zig.put1748;
const rev1758 = transform_zig.rev1758;
const satShl6_1641 = transform_zig.satShl6_1641;
const shift1749 = transform_zig.shift1749;
const shift1757 = transform_zig.shift1757;
const y8_1610 = transform_zig.y8_1610;

const x00_zig = @import("x00.zig");
const execX00 = x00_zig.execX00;

const x02_zig = @import("x02.zig");
const execX02Mode = x02_zig.execX02Mode;
const x02Common = x02_zig.x02Common;
const x02YSide = x02_zig.x02YSide;

const x03_zig = @import("x03.zig");
const execX03Agu = x03_zig.execX03Agu;
const execX03Mode0 = x03_zig.execX03Mode0;
const execX03Xrd = x03_zig.execX03Xrd;
const x03AIndex = x03_zig.x03AIndex;
const x03AluValue = x03_zig.x03AluValue;
const x03CondJump = x03_zig.x03CondJump;
const x03ProductHigh = x03_zig.x03ProductHigh;
const x03ProductLow = x03_zig.x03ProductLow;
const x03RYRead = x03_zig.x03RYRead;

const x04_zig = @import("x04.zig");
const execX04Agu = x04_zig.execX04Agu;

const x0e_zig = @import("x0e.zig");
const execLd0e = x0e_zig.execLd0e;
const execPsel = x0e_zig.execPsel;
const execX0E = x0e_zig.execX0E;

const x0f_zig = @import("x0f.zig");
const execRimm = x0f_zig.execRimm;
const execSte = x0f_zig.execSte;
const execSte011 = x0f_zig.execSte011;
const execStx0f = x0f_zig.execStx0f;

const x10_zig = @import("x10.zig");
const execAgu10r = x10_zig.execAgu10r;
const execBcc = x10_zig.execBcc;
const execEalu = x10_zig.execEalu;
const execLdi2 = x10_zig.execLdi2;
const execPair = x10_zig.execPair;
const execX10Alu = x10_zig.execX10Alu;
const execXld10 = x10_zig.execXld10;
const execYld10 = x10_zig.execYld10;
const execYstm = x10_zig.execYstm;

const x11_zig = @import("x11.zig");
const execJr2 = x11_zig.execJr2;

const x12_zig = @import("x12.zig");
const execTst = x12_zig.execTst;
const execX12Agu = x12_zig.execX12Agu;
const execX12Aset = x12_zig.execX12Aset;
const tstCond = x12_zig.tstCond;
const tstCondOf = x12_zig.tstCondOf;

const x13_zig = @import("x13.zig");
const execMul13 = x13_zig.execMul13;
const execX13Agu = x13_zig.execX13Agu;
const execX13St = x13_zig.execX13St;

const x14_zig = @import("x14.zig");
const execPc14 = x14_zig.execPc14;
const execX14A = x14_zig.execX14A;
const execXst = x14_zig.execXst;
const execYagu = x14_zig.execYagu;
const execYpair = x14_zig.execYpair;
const execYrm = x14_zig.execYrm;
const execYtst = x14_zig.execYtst;
const pc14C3PMeasured = x14_zig.pc14C3PMeasured;

const x15_zig = @import("x15.zig");
const execX15Alu = x15_zig.execX15Alu;
const execX15Pt = x15_zig.execX15Pt;

const x16_zig = @import("x16.zig");
const execStreamRead = x16_zig.execStreamRead;
const execX16Agu = x16_zig.execX16Agu;
const execX16Agu100 = x16_zig.execX16Agu100;
const execX16Agu2 = x16_zig.execX16Agu2;
const execX16AguMul = x16_zig.execX16AguMul;
const execX16AluX = x16_zig.execX16AluX;
const execX16B16 = x16_zig.execX16B16;
const execX16Esa = x16_zig.execX16Esa;
const execX16Hd = x16_zig.execX16Hd;
const execX16Ld = x16_zig.execX16Ld;
const execX16Mac = x16_zig.execX16Mac;
const execX16Mul = x16_zig.execX16Mul;
const execX16Mul2 = x16_zig.execX16Mul2;
const execX16Sh = x16_zig.execX16Sh;
const execX16St2 = x16_zig.execX16St2;
const execX16Xld = x16_zig.execX16Xld;
const execX16Xs = x16_zig.execX16Xs;
const execX16XsA = x16_zig.execX16XsA;
const x16Call = x16_zig.x16Call;
const x16Jump = x16_zig.x16Jump;
const x16YSave = x16_zig.x16YSave;

const x18_zig = @import("x18.zig");
const execX18Br = x18_zig.execX18Br;
const execX18C0 = x18_zig.execX18C0;
const execX18C1 = x18_zig.execX18C1;
const execX18C2 = x18_zig.execX18C2;
const execX18C3 = x18_zig.execX18C3;
const execX18C4 = x18_zig.execX18C4;
const execX18C5 = x18_zig.execX18C5;
const execX18C7 = x18_zig.execX18C7;
const execX18Imm = x18_zig.execX18Imm;
const execX18Mpy = x18_zig.execX18Mpy;
const execX18Xrd = x18_zig.execX18Xrd;
const x18Alu110 = x18_zig.x18Alu110;
const x18PWrite = x18_zig.x18PWrite;

/// The word-exact rules key on a bundle's first word (and second, where they fix one): a bundle
/// no rule names runs executeSlotsImpl's lean instance, its `full and` rules compiled out (same
/// result, those rules being false for it).  A new word-exact rule guards its condition with
/// `full and (...)` and adds its key to ruleBundle; a test checks every such condition's key.
pub fn executeSlots(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    if (ruleBundle(bundle)) return executeSlotsImpl(true, gpa, state, bundle);
    return executeSlotsImpl(false, gpa, state, bundle);
}

/// Whether some word-exact rule of executeSlotsImpl names this bundle's first word (with its
/// second, where the rule fixes one).
fn ruleBundle(bundle: []const u32) bool {
    if (bundle.len == 0) return false;
    switch (bundle[0]) {
        0x000001C0,
        0x0D0999CB,
        0x41BF928A,
        0x40C00748,
        0x42E40227,
        0x42ED60E7,
        0x4C2E2107,
        0x6040D9EB,
        0x618000EB,
        0x80000015,
        0x8016310B,
        0xC0C006E8,
        0x40091445,
        0x400A2445,
        => return true,
        else => {},
    }
    if (bundle.len < 2) return false;
    return switch (@as(u64, bundle[0]) << 32 | bundle[1]) {
        0x30000016_80002003,
        0x00000380_CCC80000,
        0x19538016_0000050B,
        0x00000017_360000E0,
        0x00000017_76000120,
        0x20402014_C2000218,
        0x0D4298D7_00C42700,
        0x04404014_C2000218,
        0x090001C3_1E040028,
        0xA1538019_37C4050D,
        0x00000017_36040080,
        0x00000002_C0000170,
        0x00000003_00000170,
        0x59538017_A8000505,
        0x14A29412_A5906001,
        0x98421813_2BE0AF02,
        0x0C000019_082C0030,
        0x4C0A8135_A1600301,
        0xB8000016_00058002,
        0xD80319D9_BEE00380,
        0x9C00100E_30060301,
        0x50E30136_5400200C,
        0x51430056_4C00200A,
        0xCC82A9D5_A1600180,
        0xFFFC01E0_0000E837,
        0x00400018_00042080,
        0x00BF5802_00000080,
        0x80A00019_02045004,
        0x00000018_21040000,
        0x00008002_00000000,
        0x0C02FB4F_A00C0210,
        0x040238AF_A00C0048,
        0x94000017_01042205,
        0x14000017_01842205,
        0x80000018_A1040001,
        0x000021C2_00000008,
        0x080001D7_130D0400,
        0x00600019_30041003,
        0x00004002_00000000,
        0x0D118063_00000000,
        0x4F0281D5_A1600301,
        0x98001004_00000501,
        0x409DD001_0002A502,
        0x00041110_40173000,
        0x00000010_A0663220,
        0x98A54E13_23AC7B02,
        0x84200019_08028838,
        0x000001C2_00000038,
        0x05380179_00000180,
        0x22E18137_224AA500,
        0x20000017_224AA500,
        0x00000002_0000A0B8,
        0x00000162_0000A0B8,
        0x9C000019_23040111,
        0x1C200016_00E55000,
        0xA0955417_68202506,
        0xB0000417_0C033B06,
        0x00982450_80E04000,
        0x00000017_8003012B,
        0xC0A7A016_00000513,
        0x00000017_56000180,
        0x00000002_00000310,
        0x60400050_AA060001,
        0x14429ED3_2000EE07,
        0x02448CD4_C2028000,
        0x1C629614_42000997,
        0x1C000017_00000940,
        0x00000019_08000A40,
        0x1202E20F_A00E0050,
        0x389E7019_00004506,
        0x0E000010_A0F74542,
        0x00041990_40172000,
        0x00001017_B10FB016,
        0x2461C014_C2000118,
        0x00000017_760701A0,
        0x00000017_760001A0,
        0x00000017_A600C1E0,
        0x04D48017_120B00C0,
        0x3091D817_000001E0,
        0xC8000016_00000397,
        0x80000017_E002810A,
        0x00280410_81004000,
        0x00A00110_A6060001,
        0x005001D9_0002A048,
        0xA3EE60B2_36780000,
        0x189CD401_00000501,
        0x18001804_01B00528,
        0x40400070_AC060008,
        0x0000C002_0002A030,
        0x00000019_0002A3B8,
        0xC0000416_92404384,
        0xA8008001_00000583,
        0x00000003_0002A068,
        0xA897D417_08002D03,
        0x28000457_28D10380,
        0x1C000016_00B0005F,
        0x00040EF0_40174000,
        0xFFFFF9C2_00000107,
        0x00054E17_00072200,
        0x18002017_A0020592,
        0x05840017_10390080,
        0x20000019_3FA40088,
        0x1C000016_00D50005,
        0x1C000016_00F50005,
        0x1C000016_00650004,
        0x1C000016_00B00016,
        0x9C000016_00B00013,
        0x3C0F8123_00000000,
        0x00040CD0_40172000,
        0x09390235_A40EE810,
        0x09821BF1_20C01B00,
        0x09821BF1_34074100,
        0x000001C2_00000068,
        0x00000018_49400050,
        0x20003804_00000500,
        0x282151D3_A4018000,
        0x285241D3_A8018000,
        0x2200000E_22750200,
        0x02C07774_C2034000,
        0x0C9001D7_000C0400,
        0x00000017_B7300040,
        0x80000457_E98B8006,
        0xD0000457_F9938303,
        0xD00000D7_68128303,
        0x00180410_81004000,
        0x4140002E_0204E000,
        0x4100002E_0504E000,
        0xD0869416_02304507,
        0x000A2451_34C41B00,
        0xC4000018_00000242,
        0x004801D6_01402000,
        0xC0000001_00000587,
        0x0E000010_A4F7E5EE,
        0x00000017_520B0160,
        0x51149004_00000503,
        0x50006804_00000503,
        0x8C000016_00000005,
        0x00200214_B3600D00,
        0x00000237_ABA00008,
        0x1C000016_00F50000,
        0x00041770_40172000,
        0x000001C2_00000100,
        0x00600036_C1046000,
        0x09DA1BB0_84004000,
        0x2200000E_42750400,
        0x1C000016_14050400,
        0xD08691C4_00000505,
        0x2FA011D7_00060400,
        0x002001D6_0000A440,
        0x00000017_320601A0,
        0x00000016_C5040001,
        0x05830017_120B00C0,
        0xB8869004_00000507,
        0x28000012_A8551535,
        0x00000003_00400000,
        0x42000019_00060614,
        0x00000002_00000048,
        0x1C0278F4_42000934,
        0x000001D6_90904000,
        0x00000419_53304000,
        0x9C85D7D5_20839400,
        0x9C85D7B5_20838C00,
        0x00000019_06A00700,
        0x01766800_61CC0088,
        0x40800236_00046200,
        0x80000016_17040005,
        0xD8002819_00004502,
        0x4000000E_03748700,
        0x4000000E_08748700,
        0x00000FF9_00240000,
        0x6A000019_000A0215,
        0x2C000019_00060C16,
        0x9C45D175_20438C00,
        0x9DE5D575_21E39400,
        0x00040230_40177000,
        0xDC333031_20240305,
        0x06E00016_00040002,
        0x20200010_60449000,
        0x43E00019_08010000,
        0xC0142430_40172109,
        0x80029E76_01200000,
        0x00025536_01080002,
        0x80025516_01080000,
        0x06A00016_00B40034,
        0x00000062_00000040,
        0x001FF820_00000020,
        0x30003004_00000502,
        0xB0040004_0002A500,
        0x00001000_02C80000,
        0x08E10010_62460000,
        0x20E5D8AF_20E98024,
        0x01E5D379_E8010008,
        0x9DE5D535_21E3AC00,
        0x9DE5D595_21E39C00,
        0x9DE5D5B5_21E38C00,
        0x9DE5D555_21E3A400,
        0x00E5DB19_01442000,
        0x00E00018_08428066,
        0x02C00058_00046562,
        0x06A00016_00040004,
        0x02E00016_02185560,
        0x02E00016_02145560,
        0x06C00056_00856000,
        0x00000036_16664000,
        0x00C00056_08046002,
        0x1C000015_2CE383B8,
        0x00000003_00000002,
        0x40429E6F_20438064,
        0xC0000010_28B87F8D,
        0x80000019_FFE80002,
        0x0045D099_48010008,
        0x0045D079_48010008,
        0x0045D0D9_48010008,
        0x0045D0B9_48010008,
        0x0C000017_4002A002,
        0x22000019_00064214,
        0x88A73804_00C80508,
        0x0884C804_20000501,
        0x40000003_00000000,
        0x00000003_3FE8A119,
        0x00400016_04043001,
        0x80000003_00000308,
        0x00000002_3E540000,
        0x0CA2A013_20000401,
        0x00000016_01000040,
        0x04000019_00044400,
        0x00100002_0000A288,
        0x040091C3_00000000,
        0x040091D5_A0098800,
        0x048091D5_A0098800,
        0x04AC2252_A2711D11,
        0x100C4252_A2721D12,
        0x840C2252_A2709D10,
        0x00000019_B1000220,
        0x80000003_1FF80280,
        0x00000002_00000280,
        0xC0000003_1FF80280,
        0x80400016_02043000,
        0x00000003_1FF80281,
        0x40000003_1FC80001,
        0x8021A016_02185000,
        0xB0A80001_0000A500,
        0x18E00019_08028003,
        0x40800010_61640000,
        0x40800010_61640001,
        0x80800010_61640000,
        0x1C000019_10048141,
        0x9C000019_10048141,
        0xC0800019_09C28001,
        0x50000016_8941A202,
        0x42400019_08028000,
        0x00202019_00345003,
        0x30100019_A6213500,
        0x8001DFF6_00040003,
        0x98A80019_00004500,
        0x00000002_2000A118,
        0x00000003_0000A118,
        0x00000003_A000F000,
        0x10000016_9C040022,
        0x80829DF8_50243007,
        0x40000015_A36A2181,
        0xC0000015_A36A2403,
        0x850198F7_00002006,
        0x01200019_0A028001,
        0x00200019_00045000,
        0x81400019_0A028001,
        0x9C000016_00000800,
        0x00000002_00002310,
        0x8040200F_A3708019,
        0x00200019_12543003,
        0x9C01A038_02570103,
        0x070081C3_00000128,
        0x0040000F_A1008000,
        0x000009C2_80000028,
        0x1E000019_40048472,
        0x080711F7_D802A011,
        0x388729F7_C002A007,
        0x2017E9F3_A8018000,
        0x9E000019_400404D4,
        0x8480B1F9_9F680002,
        0x1E000019_40040478,
        0xAC8491F7_0002A005,
        0x5C02D1F5_A1600082,
        0x3805A9F5_A1600301,
        0xC40631F5_A1600101,
        0x200279F7_4002A004,
        0xC886E9F5_A1600102,
        0x9E000019_B0048BF1,
        0x1E000019_E0048CD3,
        0x9E000019_B00487A3,
        0xC0000003_4000F002,
        0x000001E2_20002000,
        0x80000003_2000F002,
        0x00000082_40002000,
        0x98154899_40000002,
        0x14B20970_84004000,
        0x9E000019_90040975,
        0x80600018_72343004,
        0x1C400018_52373502,
        0x00000002_80002028,
        0x18F001C4_2000F501,
        0x08600019_081F0011,
        0x00000003_DF802119,
        0x10003004_4000ED00,
        0x00000002_00000110,
        0x98F00004_00000501,
        0x30F09064_00000500,
        0x00000019_A000E810,
        0x00000002_00002118,
        0x1C400018_12373502,
        0xA4000017_2002A004,
        0x00000002_00002000,
        0x10000013_A809A131,
        0x00000016_82040000,
        0x1C400018_12373307,
        0x80E00019_30043004,
        0x88F00004_00000500,
        0x00000003_00002008,
        0x154118D9_1FC80003,
        0xB54418D7_A002A006,
        0x094218D7_4002A001,
        0xC6600019_080A8D01,
        0x8C200012_A0018541,
        0x8C200012_A0018521,
        0x00800018_32243005,
        0x10002019_A4020800,
        0x094118D7_4002A001,
        0xB4000017_B802A016,
        0x06600019_08088D00,
        0x07C00012_22084000,
        0x84A29DB3_62240303,
        0x14402492_A0100001,
        0x80000136_82140000,
        0x00000002_00000000,
        0x00000002_00002098,
        0x00000002_0002A010,
        0x00000003_00000000,
        0x00000003_00000080,
        0x00000003_00000100,
        0x00000003_00300120,
        0x00000003_00340108,
        0x00000003_06000000,
        0x00000003_07880000,
        0x00000010_BA040200,
        0x00000017_00028039,
        0x00000017_96330060,
        0x00000018_46A40004,
        0x00000018_48800010,
        0x00000018_C9800020,
        0x00000019_00040000,
        0x00000019_20040004,
        0x00000122_00000108,
        0x000001D7_2003005B,
        0x00000D40_001C0140,
        0x00004000_00340000,
        0x00007FF9_00540005,
        0x0000F800_01800018,
        0x000101C2_00000000,
        0x00021FD6_07000006,
        0x00029DD7_37208000,
        0x001801D6_00002160,
        0x001801D6_08002040,
        0x001801D6_13402040,
        0x00200014_B2E40F02,
        0x00200018_1A428000,
        0x002001D6_00002160,
        0x002001D6_08002040,
        0x002001D6_13402040,
        0x005001C3_00480008,
        0x005001D7_8002A060,
        0x00800036_36006000,
        0x0084FC42_00000008,
        0x00C00019_66041006,
        0x00C5D899_02142000,
        0x00E00018_08428004,
        0x00E02FF8_48010004,
        0x00E268D6_02845006,
        0x0102F2D7_020C0000,
        0x017469C0_00000008,
        0x017519C0_00000088,
        0x01768800_00580098,
        0x01A2F2B7_020C0000,
        0x026003F7_4283CA00,
        0x02C02012_A0000003,
        0x050098F5_A60AA800,
        0x050098F5_A80AA800,
        0x050098F5_A96AA882,
        0x078001C3_00000050,
        0x08856819_00004502,
        0x0A000019_081C0068,
        0x0C054E17_18069200,
        0x0E207FF6_00251230,
        0x10000019_082C0010,
        0x10000019_1B880318,
        0x10808017_20000000,
        0x10946890_4016010B,
        0x10A00012_AE902006,
        0x10A6A416_02504501,
        0x18952416_03304501,
        0x1F6009D7_00050400,
        0x00018410_00020000,
        0x00823A96_01050105,
        0x21510017_171000C0,
        0x50860004_1FC8052B,
        0x50A6A004_0002A503,
        0x00000019_0002A370,
        0x00000018_00040180,
        0x00000817_30004008,
        0x00040450_40174000,
        0x0C224850_44160000,
        0x10C00137_9006A800,
        0x1142A817_B20CE19C,
        0x12227916_00545500,
        0x18176EF0_41860000,
        0x189DD004_0002A504,
        0x18C5DAF7_C00E0000,
        0x190281E3_00180118,
        0x1C000015_26C383A0,
        0x1C007FF6_10870606,
        0x1C629618_08010A42,
        0x1C833543_00000140,
        0x1CA00018_0013E306,
        0x1CA01016_00145350,
        0x1CA01016_00145590,
        0x1D0330E3_00000018,
        0x1D201016_00145350,
        0x1D201016_00145590,
        0x1E000019_500D0603,
        0x20001817_68000501,
        0x20001817_68000581,
        0x2D0001C3_000001C8,
        0x300000F6_17065380,
        0x30003019_9A205505,
        0x3282AD57_9802A076,
        0x3E02F230_E02014C3,
        0x3E9FB2D6_17040004,
        0x40000016_00940004,
        0x40041817_68000501,
        0x40041817_68000581,
        0x40054E0F_A25E0961,
        0x40600034_4A000010,
        0x42226FF7_003C001E,
        0x428215AF_20838202,
        0x44DFB076_007610B0,
        0x4C000018_00010400,
        0x4C000018_00010500,
        0x4C054E17_C037281E,
        0x50144830_4416022C,
        0x50344890_4016022C,
        0x5405DB10_E00C5A9A,
        0x609E1017_00000D32,
        0x609E4004_0044053A,
        0x60A739D7_0D000500,
        0x61966890_46160000,
        0x70848017_43000140,
        0x80000003_20000009,
        0x80000003_40000191,
        0x80000076_13000004,
        0x82CD2FF2_B2D03002,
        0x840410F6_00F50300,
        0x840C3592_A0128510,
        0x84A00013_23AC6102,
        0x86000019_00061214,
        0x990281E3_A0000119,
        0x9C000016_00850003,
        0x9C05D895_660003C0,
        0x9C05D935_24000506,
        0x9C600018_00001007,
        0x9C85D055_20838C00,
        0x9CA5D6D5_20A38C00,
        0x9CA5D6D5_20A39400,
        0x9CA5D6F5_20A38C00,
        0x9CA5D6F5_20A39400,
        0xA0200017_60300002,
        0xA2000010_BE07636D,
        0xAD0101D7_180020A5,
        0xB0A07FD3_20001200,
        0xBE0411D6_140504A0,
        0xC0000015_A36D5100,
        0xC0000015_A36EE900,
        0xC0000015_A56D5100,
        0xC40289D6_13004000,
        => true,
        else => false,
    };
}

/// The words that save an inverted flag through an s register (facts 1674, 1678, 1792).
fn savesFlag(bundle: []const u32) bool {
    if (bundle.len != 2) return false;
    return switch ((@as(u64, bundle[0]) << 32) | bundle[1]) {
        0x9C45D175_20438C00,
        0x9C85D7B5_20838C00,
        0x9C85D7D5_20839400,
        0x9CA5D6D5_20A39400,
        0x9CA5D6F5_20A38C00,
        0x9DE5D535_21E3AC00,
        0x9DE5D555_21E3A400,
        0x9DE5D575_21E39400,
        0x9DE5D595_21E39C00,
        0x9DE5D5B5_21E38C00,
        => true,
        else => false,
    };
}

fn executeSlotsImpl(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!void {
    var late: Late(full) = .{};
    defer late.finish(gpa, state, bundle);
    // Inlined, the ordinary bundle's few values stay in registers.
    return @call(if (full) .never_inline else .always_inline, runSlots, .{ full, gpa, state, bundle, &late });
}

fn runSlots(comptime full: bool, gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(full)) RunError!void {
    // The word-exact rules outgrow the default comptime branch quota.
    @setEvalBranchQuota(20000);
    // 1650 (ck111, pkt_k1): st.y 20e5d8af 20e98024 also stores its value to Y:0x2EC5, the immediate it loads
    // e1 with (kit 511), beside the generic's Y:[e4] (0x2ED8): 40002829 reads the count back from 0x2EC5 and
    // 59a40287 adds 1, so silicon's second pass has R6 = s6 = s7 = 2 and packet 0 ends with Y:0x2EC5 = Y:0x2ED8
    // = 2.  INFERRED from the route.
    const y1650: ?u32 = if (full and (wordsEq(bundle, &.{ 0x20E5D8AF, 0x20E98024 }))) state.e[4] else null;
    if (y1650) |v| {
        late.set.insert(.y1650);
        late.v.y1650 = v;
    }
    // 1660 (ck124, ck125; INFERRED placement): c0142430 40172109 (bcc c0142430 40172109) also writes R6 <-
    // its new e2 (0x109C, 0x109D on the second pass), which silicon holds at b0003017 28000580 ...
    const r1660 = full and wordsEq(bundle, &.{ 0xC0142430, 0x40172109 });
    if (r1660) {
        late.set.insert(.r1660);
    }
    // 1662 (kits 527, 529): 43e00019 08010000 00001b24 68580000 leaves A1 <- Y:[e4] (0xA04 / 0xD04 in kit
    // 463's frames, whatever A16, A1, A11, R2, s9 or e2 hold), not the AGU value A16; s15 <- A16 and X:[old
    // A1] <- s9 stand.  Only that word.
    const a1662: ?u32 = if (full and wordsEq(bundle, &.{ 0x43E00019, 0x08010000, 0x00001B24, 0x68580000 })) state.getY(state.e[4] & 0xFFFF) orelse 0 else null;
    if (a1662) |v| {
        late.set.insert(.a1662);
        late.v.a1662 = v;
    }
    // 1663 (kits 530, 532): (20200010 60449000, A16 <- #0) also clears R2 (0x3002 / 0x1122 in kit 463's
    // frames, p 0 and 1).  Only that word.
    const r1663 = full and wordsEq(bundle, &.{ 0x20200010, 0x60449000 });
    if (r1663) {
        late.set.insert(.r1663);
    }
    // 1666 (kit 538, mk108): dc333031 20240305 s6 <- sat24((s6 + s7) << 6), 00000036 16664000 ..'s form, over
    // the generic's unshifted sum; its e1 step is the generic's.  06e00016 00040002 .. 06e00016 00040002
    // 8c000105 also writes e4 <- s6[23:8] beside the generic's s7 <- e8.  Only those words.
    const s6_1666: ?u32 = if (full and wordsEq(bundle, &.{ 0xDC333031, 0x20240305 })) satShl6_1641(state.s[6], state.s[7]) else null;
    if (s6_1666) |v| {
        late.set.insert(.s6_1666);
        late.v.s6_1666 = v;
    }
    const e4_1666: ?u32 = if (full and wordsEq(bundle, &.{ 0x06E00016, 0x00040002, 0x8C000105 })) (state.s[6] >> 8) & 0xFFFF else null;
    if (e4_1666) |v| {
        late.set.insert(.e4_1666);
        late.v.e4_1666 = v;
    }
    // 1667 (kit 540, mk108, mk109): 000001c0 b7840008 .. leaves e1 = s7, the value it stores at Y:[e1] (the
    // output ring's ready flag on the route), not the cell's old value; 1ac29494 0a200600 then hands it to
    // X:0x14A4.  00040230 40177000 00040230 40177000 steps e1 by 1.  Only those words.
    const e1_1667: ?u32 = if (!full) null else if (wordsEq(bundle, &.{ 0x000001C0, 0xB7840008, 0x0000001F, 0x00000001, 0x0010C020, 0x14000030, 0x00000000 }))
        state.s[7] & 0xFFFF
    else if (wordsEq(bundle, &.{ 0x00040230, 0x40177000 }))
        (state.e[1] +% 1) & 0xFFFF
    else
        null;
    if (e1_1667) |v| {
        late.set.insert(.e1_1667);
        late.v.e1_1667 = v;
    }
    // 1668, 1782 (kits 541, 609): 4000000e 03748700 and 4000000e 08748700 4000000e 08748700 read an 8-bit
    // field when p<S[27:24]> is 0: s7 <- the stream's next byte (0x12 under the pattern, 0 with the stream
    // off) and 0 when the flag is set.  The fill element's length escape.  That the read consumes the
    // byte is INFERRED.  Only those words.
    if (full and (wordsEq(bundle, &.{ 0x4000000E, 0x03748700 }) or wordsEq(bundle, &.{ 0x4000000E, 0x08748700 }))) {
        state.s[7] = if (state.p[bundle[1] >> 24] != 0) 0 else streamBits(state, 8) orelse return;
        return;
    }
    // 1784 (ck164, ck165): 6a000019 000a0215 .. also writes p1 <- (R10 != #{w3[4:0], w2[31]} = 11), so
    // codebook 11 falls through cd41a8d0 800203b4 into the escape loop (silicon has p1 = 0 at 5000d017
    // 28000503 .. there, 1 on the other codebooks' route).  "!=" against "<" is OPEN, as is A10, equal to R10
    // there.  Only that word.
    const p1_1784: ?u8 = if (full and wordsEq(bundle, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 })) @intFromBool(state.r[10] & 0xFFFF != 11) else null;
    if (p1_1784) |v| {
        late.set.insert(.p1_1784);
        late.v.p1_1784 = v;
    }
    // 1785: 1c000016 00f50000 .. also stores the pair's first value, 214's Y:[e<w2[24:21]>] <- s<w2[3:0]>
    // (INFERRED: the escape loop's other store is 00041770 40172000).  Only that word.
    if (full and wordsEq(bundle, &.{ 0x1C000016, 0x00F50000, 0xE9750002 }))
        state.putY(gpa, state.e[11], state.s[2] & 0xFFFF) catch return RunError.OutOfMemory;
    // 1789 (packet 4's dump): 00000ff9 00240000 17010993 04000000 also clears Y:[e2], e2 read before the word: its loop empties the
    // scale factors from 0x13CE before a channel's are read, so a band without data keeps 0 (silicon
    // has 0 in all 19).  That the 0 is a constant is INFERRED.  Only that word.
    if (full and wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 }))
        state.putY(gpa, state.e[2], 0) catch return RunError.OutOfMemory;
    // 1669 (kit 541): d8002819 00004502 0003b000 90000000 leaves e5 = R11 + 5 (0x3010 / 0x11C0 in kit 463's
    // frames), not #5: with R11 twice the slot, the output ring's next ready flag (Y:[5 + 2 slot]).  R11 is
    // read before the word.  Only that word.
    const e5_1669: ?u32 = if (full and wordsEq(bundle, &.{ 0xD8002819, 0x00004502, 0x0003B000, 0x90000000 })) (state.r[11] +% 5) & 0xFFFF else null;
    if (e5_1669) |v| {
        late.set.insert(.e5_1669);
        late.v.e5_1669 = v;
    }
    // 1670 (kit 542): 40800236 00046200 e0250034 writes s4 <- #h[20:5] = 0x11 and s2 <- 0, both frames, p 0
    // and 1; whether s2's 0 is a load is OPEN.  Only that word.
    if (full and wordsEq(bundle, &.{ 0x40800236, 0x00046200, 0xE0250034 })) {
        state.s[4] = (bundle[0] >> 5) & 0xFFFF;
        state.s[2] = 0;
        return;
    }
    // 1671 (kit 542): 80000016 17040005 40016000 also steps A11 by 1.  Only that word.
    const a11_1671: ?u32 = if (full and wordsEq(bundle, &.{ 0x80000016, 0x17040005, 0x40016000 })) (state.readA(11) +% 1) & 0xFFFF else null;
    if (a11_1671) |v| {
        late.set.insert(.a11_1671);
        late.v.a11_1671 = v;
    }
    // 1672 (kits 541, 543): 01766800 61cc0088 .. also writes s11 <- R8, read before the word (0x3008, 0x1188
    // and a planted 0x77), p all 0.  With p all 1 it leaves the kit: OPEN. Only that word.
    const s11_1672: ?u32 = if (full and wordsEq(bundle, &.{ 0x01766800, 0x61CC0088, 0x00000000, 0x00000003, 0xC8100000, 0x07000008, 0x0000B004 })) state.r[8] else null;
    if (s11_1672) |v| {
        late.set.insert(.s11_1672);
        late.v.s11_1672 = v;
    }
    // 1677 (kits 550 - 552): 00000419 53304000 81008701 81e78000 also writes p2 <- (A15 != 1), read before
    // the word: A15 is c0000016 00040007 ..'s three stream bits.  Only that word.
    const p2_1677: ?bool = if (full and wordsEq(bundle, &.{ 0x00000419, 0x53304000, 0x81008701, 0x81E78000 })) state.readA(15) & 0xFFFF != 1 else null;
    if (p2_1677) |v| {
        late.set.insert(.p2_1677);
        late.v.p2_1677 = v;
    }
    // 1687 (kit 559): 000001d6 90904000 600021ac also clears p3 (frames A and B, p all 1).
    if (full and wordsEq(bundle, &.{ 0x000001D6, 0x90904000, 0x600021AC })) {
        late.set.insert(.w000001d6);
    }
    // 1689 (kit 560): 1c0278f4 42000934 also writes A8 <- #head[20:5] = 0x13C7.
    if (full and wordsEq(bundle, &.{ 0x1C0278F4, 0x42000934 })) {
        late.set.insert(.w1c0278f4);
    }
    // 1691 (kit 560): 00000002 00000048 00006000 04900000 00007019 c0020800 also writes e2 <- e9 - 1, p3 <-
    // (that > 0, signed 16) and e9 <- 0, and its s3 is 0 (x17's X word read 0xE00000 there).  Only that word.
    const e9_1691: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000002, 0x00000048, 0x00006000, 0x04900000, 0x00007019, 0xC0020800 })) (state.e[9] -% 1) & 0xFFFF else null;
    if (e9_1691) |v| {
        late.set.insert(.e9_1691);
        late.v.e9_1691 = v;
    }
    // 1692 (kits 560 - 562): 42000019 00060614 0a6a2000 21d60000 also writes p3 <- (A12 == 0), read before
    // the word: A12 alone zero sets it, every other A zero clears it.
    const p3_1692: ?u8 = if (full and wordsEq(bundle, &.{ 0x42000019, 0x00060614, 0x0A6A2000, 0x21D60000 })) @intFromBool(state.readA(12) & 0xFFFF == 0) else null;
    if (p3_1692) |v| {
        late.set.insert(.p3_1692);
        late.v.p3_1692 = v;
    }
    // 1693 (kit 560): 00000003 00400000 1d800000 10082800 278e0000 00a0c100 also writes A10 <- R2 + 0x13C7
    // (w4[31:17]; 0x3002 gave 0x43C9), R2 read before the word.
    const a10_1693: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000003, 0x00400000, 0x1D800000, 0x10082800, 0x278E0000, 0x00A0C100 })) (state.r[2] +% 0x13C7) & 0xFFFF else null;
    if (a10_1693) |v| {
        late.set.insert(.a10_1693);
        late.v.a10_1693 = v;
    }
    // 1694 (kit 560): 28000012 a8551535 also counts e2 <- e2 - 1, p4 <- (new e2 > 0), as 00000010 a0064840
    // does.  Only that word.
    const e2_1694: ?u32 = if (full and wordsEq(bundle, &.{ 0x28000012, 0xA8551535 })) (state.e[2] -% 1) & 0xFFFF else null;
    if (e2_1694) |v| {
        late.set.insert(.e2_1694);
        late.v.e2_1694 = v;
    }
    // 1699 (kit 566): 1c000016 14050400 42020742 also writes p1 <- (R8 >= the group's end), 16-bit signed:
    // clear with R8 = 0 alone, set with every register 0.  INFERRED: the end is A10, as 8050aeac's test (no
    // single zero in s, e or A clears p1).
    const p1_1699: ?u8 = if (full and wordsEq(bundle, &.{ 0x1C000016, 0x14050400, 0x42020742 })) @intFromBool(sx16((state.r[8] -% state.readA(10)) & 0xFFFF) >= 0) else null;
    if (p1_1699) |v| {
        late.set.insert(.p1_1699);
        late.v.p1_1699 = v;
    }
    // 1710 (kit 572): the group loop's section data.  d0869416 02304507 .. reads s2 <- 4 stream bits (the
    // codebook), 000a2451 34c41b00 s4 <- s4 bits (the length; 5 measured) and c4000018 00000242 .. s2 <- s4
    // bits (the length after an escape; by analogy).  A width over 16, as the kits' frames have, read 0
    // (565).
    if (full) if (sectionRead(bundle)) |r| {
        const n: usize = if (r.fixed != 0) r.fixed else state.s[4];
        const v = if (n > 16) 0 else streamBits(state, n) orelse return;
        try executeSlotsImpl(false, gpa, state, bundle);
        state.s[r.dest] = v;
        return;
    };
    // 1700 (kit 565): d08691c4 00000505 .. writes e11 <- R10 + 0x10D2, R13 and A2 <- s4.
    if (full and wordsEq(bundle, &.{ 0xD08691C4, 0x00000505, 0x00040000, 0x00680000, 0x10000000, 0x81040080 })) {
        const v = state.s[4] & 0xFFFF;
        state.e[11] = (state.r[10] +% 0x10D2) & 0xFFFF;
        state.r[13] = v;
        state.setA(2, v);
        return;
    }
    // 1701 (kits 565, 566, 572): 2fa011d7 00060400 4400000a writes e6 <- s2 and p2 <- (R5 != s4): a section
    // length that is not the escape value.
    if (full and wordsEq(bundle, &.{ 0x2FA011D7, 0x00060400, 0x4400000A })) {
        state.e[6] = state.s[2] & 0xFFFF;
        state.p[2] = @intFromBool((state.r[5] ^ state.s[4]) & 0xFFFF != 0);
        return;
    }
    // 1702 (kit 565): 002001d6 0000a440 a0c20300 also writes p1 <- p1 or p2 (0 with p all clear, 1 with all
    // set, 1 on the route with p2 alone).
    if (full and wordsEq(bundle, &.{ 0x002001D6, 0x0000A440, 0xA0C20300 })) state.p[1] |= state.p[2];
    // 1703 (kits 565, 566, 572): 00000017 320601a0 4004df40 writes e6 and R10 <- e13 + 1 and jumps q +
    // sx11(S2[24:14]) = q + 0x13 on p1 alone.
    if (full and wordsEq(bundle, &.{ 0x00000017, 0x320601A0, 0x4004DF40 })) {
        const v = (state.e[13] +% 1) & 0xFFFF;
        if (state.p[1] != 0) state.pending_jmp_offset = 0x13;
        state.e[6] = v;
        state.r[10] = v;
        return;
    }
    // 1704 (kit 565): 00000016 c5040001 4000e0c0 writes A2 beside R7 <- A2 - R3.
    const a2_1704: ?u32 = if (full and wordsEq(bundle, &.{ 0x00000016, 0xC5040001, 0x4000E0C0 })) (state.readA(2) -% state.r[3]) & 0xFFFF else null;
    if (a2_1704) |v| {
        late.set.insert(.a2_1704);
        late.v.a2_1704 = v;
    }
    // 1705 (kits 565, 567): 00000002 00000110 .. also writes e2 <- e2 + 1 and A5 <- A5 + A7 - R6.
    const w0000000200000110 = full and wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x00C00000, 0x106814A7, 0x00000810, 0x05800800 });
    const e2_1705: u32 = (state.e[2] +% 1) & 0xFFFF;
    const a5_1705: u32 = (state.readA(5) +% state.readA(7) -% state.r[6]) & 0xFFFF;
    if (w0000000200000110) {
        late.set.insert(.w0000000200000110);
        late.v.a5_1705 = a5_1705;
        late.v.e2_1705 = e2_1705;
    }
    // 1706 (kit 565): 05830017 120b00c0 .. writes e11 and R7 <- e6 + 1, A6 <- R13.
    if (full and wordsEq(bundle, &.{ 0x05830017, 0x120B00C0, 0x400000FA })) {
        const v = (state.e[6] +% 1) & 0xFFFF;
        state.setA(6, state.r[13] & 0xFFFF);
        state.e[11] = v;
        state.r[7] = v;
        return;
    }
    // 1707 (kit 565): b8869004 00000507 .. writes s2 and R8 <- A5, e15 <- R7 + 0x10D2.
    if (full and wordsEq(bundle, &.{ 0xB8869004, 0x00000507, 0x01400000, 0x78400005, 0x00000810, 0x1B002400 })) {
        const v = state.readA(5) & 0xFFFF;
        state.e[15] = (state.r[7] +% 0x10D2) & 0xFFFF;
        state.s[2] = v;
        state.r[8] = v;
        return;
    }
    // 1708 (kits 568, 570): what a run of words write beside, or in place of, the generic.
    const pre1708 = if (full) Pre1708.read(state, bundle) else null;
    if (pre1708) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1708) |v| {
        late.set.insert(.pre1708);
        late.v.pre1708 = v;
    }
    // 1716 (kits 575, 577): three more stream reads in the Huffman handlers.  4140002e 0204e000 and 4100002e
    // 0504e000 drop one bit and write s10 / s8 <- 1; 00180410 81004000 is R8 <- 4 bits.
    if (full) if (wordsEq(bundle, &.{ 0x00180410, 0x81004000 })) {
        state.r[8] = streamBits(state, 4) orelse return;
        return;
    };
    // 1720 (kits 578 to 585): the section data's reads.  b0000417 0c033b06 .. is R7 <- 9 bits and e13 <- e6 +
    // R6; 00982450 80e04000 and 40993c45 are 1727's decode; c0000416 92404384 .. is s2 <- 5 bits beside
    // 1719's.  00280410 81004000 is R8 <- 6 bits.
    if (full) if (wordsEq(bundle, &.{ 0xB0000417, 0x0C033B06, 0x60002002 })) {
        const v = streamBits(state, 9) orelse return;
        state.e[13] = (state.e[6] +% state.r[6]) & 0xFFFF;
        state.r[7] = v;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x00982450, 0x80E04000 })) {
        state.r[7] = streamVlc(state, state.s[4]) orelse return;
        return;
    };
    // One bit each: 0x883 R3, 0x8CA s4, 0x8D8 R5.
    const bit_1720: u32 = if (!full) 0 else if (wordsEq(bundle, words1719[9])) 1 else if (wordsEq(bundle, &.{ 0xA0955417, 0x68202506, 0x00000033 })) 2 else if (wordsEq(bundle, words1719[15])) 3 else 0;
    const bitv_1720: u32 = if (bit_1720 != 0) streamBits(state, 1) orelse return else 0;
    if (bit_1720 != 0) {
        late.set.insert(.bit_1720);
        late.v.bit_1720 = bit_1720;
        late.v.bitv_1720 = bitv_1720;
    }
    const s2_1720: ?u32 = if (full and wordsEq(bundle, &.{ 0xC0000416, 0x92404384, 0x6000201C })) (streamBits(state, 5) orelse return) else null;
    if (s2_1720) |v| {
        late.set.insert(.s2_1720);
        late.v.s2_1720 = v;
    }
    // 1722: c0c006e8 is Y:[e7] <- s3 alone.
    if (full) if (wordsEq(bundle, &.{0xC0C006E8})) {
        state.putY(gpa, state.e[7], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x00280410, 0x81004000 })) {
        state.r[8] = streamBits(state, 6) orelse return;
        return;
    };
    if (full) if (wordsEq(bundle, &.{ 0x4140002E, 0x0204E000 }) or wordsEq(bundle, &.{ 0x4100002E, 0x0504E000 })) {
        // 1787: only while p<S1[27:24]> is clear, as the conditional reads before it: the ninth bit of
        // an escape's prefix.  The kits read it with p 0 (INFERRED for p 1, whose rows show no count).
        if (state.p[bundle[1] >> 24] == 0) _ = streamBits(state, 1) orelse return;
        state.s[if (bundle[0] == 0x4140002E) 10 else 8] = 1;
        return;
    };
    // 1788 (ck164): the rest of the escape.  43020445 (43020445, 43020445), 43010445 and 43050445 copy the
    // stream's bit position into s<h[18:15]>, 16 bits, so that the difference across the prefix is its
    // length; 40091445 and 400a2445 read s<h[14:11]> bits into s<h[18:15]>.  INFERRED from the standard's
    // escape; the position's width and wrap are OPEN.
    if (full and bundle.len == 1 and state.stream_on) {
        const d: usize = (bundle[0] >> 15) & 0xF;
        switch (bundle[0]) {
            0x40091445, 0x400A2445 => {
                const n = state.s[(bundle[0] >> 11) & 0xF] & M24;
                state.s[d] = if (n == 0 or n > 16) 0 else streamBits(state, n) orelse return;
                return;
            },
            else => {},
        }
    }
    // 1715: the rest of those handlers.
    const pre1715: ?Pre1715 = if (full) blk: {
        var pre = Pre1715.read(state, bundle) orelse break :blk null;
        if (state.stream_on and (pre.k == 21 or pre.k == 23)) pre.yd = streamVlc(state, pre.s[7]) orelse return;
        break :blk pre;
    } else null;
    if (pre1715) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1715) |v| {
        late.set.insert(.pre1715);
        late.v.pre1715 = v;
    }
    // 1719: a run of words.
    const pre1719 = if (full) Pre1719.read(state, bundle) else null;
    if (pre1719) |pre| if (pre.alone()) return pre.apply(state);
    if (pre1719) |v| {
        late.set.insert(.pre1719);
        late.v.pre1719 = v;
    }
    // 1722: a run of words (whose store is here).
    const pre1722 = if (full) Pre1722.read(state, bundle) else null;
    if (pre1722) |pre| if (pre.alone()) {
        if (pre.k == 22) state.putY(gpa, pre.e[5], pre.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        return pre.apply(state);
    };
    if (pre1722) |v| {
        late.set.insert(.pre1722);
        late.v.pre1722 = v;
    }
    // 1730: a run of words.
    const pre1730 = if (full) Pre1730.read(state, bundle) else null;
    if (pre1730) |pre| if (pre.k == 19 or pre.k == 15 or pre.k == 49 or pre.k == 33) return pre.apply(state);
    if (pre1730) |pre| if (pre.k == 50) return if (state.p[1] != 0) RunError.UnknownForm else pre.apply(state);
    if (pre1730) |v| {
        late.set.insert(.pre1730);
        late.v.pre1730 = v;
    }
    // 1673 (kits 542, 544): 00000019 06a00700 81020000 41e78002 sets p8, in both frames and with s, e, R and
    // A all zero.  A constant or a compare true in every measured frame: OPEN.  Only that word.
    const p8_1673 = full and wordsEq(bundle, &.{ 0x00000019, 0x06A00700, 0x81020000, 0x41E78002 });
    if (p8_1673) {
        late.set.insert(.p8_1673);
    }
    // 1657 (kit 520): (41bf928a, no form) stores s15 at X:[A18] (X:0x11C4 on the route and in the kits, A18
    // unseeded there), not the Y:[e4] value the generic stores; its R6 <- Y:[e4] stands.
    const w41bf928a: ?[2]u32 = if (full and (bundle.len == 1 and bundle[0] == 0x41BF928A)) .{ state.readA(18) & 0xFFFF, state.s[15] & M24 } else null;
    if (w41bf928a) |v| {
        late.set.insert(.w41bf928a);
        late.v.w41bf928a = v;
    }
    // 1580 (kits 434-436, ck46): x18 1ca00018 0013e306 80000000 a006002b also jumps on p7 (p_k = bits 0..2 of
    // k jumped, bit 3 not) to q + w1[29:18] = q + 4, 3282ad57 9802a076 .., which then runs twice (its delay
    // slot and its target).  1562 / 1563's predicate field w1[30:27] is 0 here; h[29:26] = 7 when it is 0
    // fits all three, OPEN.  Only that word.
    const d8 = full and (bundle.len == 4 and bundle[0] == 0x1CA00018 and bundle[1] == 0x0013E306 and bundle[2] == 0x80000000 and bundle[3] == 0xA006002B);
    // Its 1501 s3 / s5 moves do not show when 3282ad57 9802a076 .. follows (kits 435, 436: s5 keeps its seed,
    // or holds the first 3282ad57 9802a076 ..'s load when taken), OPEN.
    if (d8) {
        late.set.insert(.d8);
    }
    // 1589 (kit 444): four words of 00029dd7 37208000 ..'s routine, after the generic handler.  Only those words.
    //   00000003 00000080 .. x03 00000003 00000080 07806000 00000001 0008d078 20d00100: s15 <- R3, p3 <- 1
    //   00000003 00000100 .. x03 00000003 00000100 07804000 02800001 000ad078 20000100: p2 <- 1
    //   017469c0 00000008 .. x01 017469c0 ... 5011e020 06800030 0000f004: s15 <- 0x11C3 for both seeds (its
    //          source OPEN: a constant, or a cell no seed reaches)
    //   017519c0 00000088 .. x01 017519c0 ... 5511e020 07000038 0000f004: s15 <- R5 (w4[27:24] = 5 against 017469c0 00000008 ..'s 0)
    const r444 = if (full) routine444(bundle) else 0;
    const r444_r3: u32 = state.r[3];
    const r444_r5: u32 = state.r[5];
    const r444_e1: u32 = state.e[1];
    const r444_p = [3]u8{ state.p[1], state.p[2], state.p[3] };
    const r444_p5: u8 = state.p[5];
    const r444_p4: u8 = state.p[4];
    if (r444 != 0) {
        late.set.insert(.r444);
        late.v.r444 = r444;
        late.v.r444_e1 = r444_e1;
        late.v.r444_p = r444_p;
        late.v.r444_p4 = r444_p4;
        late.v.r444_p5 = r444_p5;
        late.v.r444_r3 = r444_r3;
        late.v.r444_r5 = r444_r5;
    }
    // s0 always reads 0 and a write to it is discarded (fact 438).
    late.set.insert(.s0);
    if (bundle.len == 0) return;
    // 1588 (ck50, kit 443): x17 00029dd7 37208000 a0355202 (S1[22:20] = 010, read as 457's stop) is a call to
    // the arm's base + S2[21:9] = 40229286, whose first word loads A1 = 0x1494 (silicon's A1 after it; e1 <-
    // #h[20:5] = 0x14EE before).  Delay bundles as 923's call, unmeasured.  Whether other stop-row words call
    // is OPEN.  Only that word.  1599 (ck59, kit 457): it also stores Y:[e1] <- s7 before the e1 write, like
    // the st.wr run around it. 1659 (k526, pkt_k1): 80029e76 01200000 .. call 80029e76 01200000 80332600 also
    // does e1 <- #h[20:5] = 0x14F3, as 00029dd7 37208000 ..'s (without its Y:[e1] <- s7: Y:0 stays 0):
    // 20029e4f 20c38000's st.wr then puts s6 at Y:0x14F3 (silicon 1), not Y:[0].  Only that word. 1796:
    // 00025536 01080002 81fa6400 and 80025516 01080000 .. 80025516 01080000 81fa3800 load e<w1[1:0], h[31]>
    // with #h[20:5] and jump by the signed S2[22:9], their next two words the delay slots: the window's
    // length class goes to Y:0x12A9 and Y:0x12A8 and the call's tail goes on at 50144830 4416022c and
    // 08167808.  INFERRED from the arms beside them and Y:0x12A9 = 2 at packet 4's end.
    if ((full and (wordsEq(bundle, &.{ 0x00025536, 0x01080002, 0x81FA6400 }))) or (full and (wordsEq(bundle, &.{ 0x80025516, 0x01080000, 0x81FA3800 })))) {
        state.e[((bundle[1] & 3) << 1) | (bundle[0] >> 31)] = (bundle[0] >> 5) & 0xFFFF;
        const off: u14 = @truncate(bundle[2] >> 9);
        state.pending_jmp_offset = @as(i14, @bitCast(off));
        return;
    }
    if (full and wordsEq(bundle, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 }) and state.p[1] != 0) {
        state.pending_jmp_offset = 0x1AF2 - 0x1AC0; // 1805
    }
    // 1812 (kit 616, p1 to p15 one at a time): 00000016 01000040 20008a1c jumps q + S2[21:9] on p2: the short
    // windows' max_sfb and grouping.
    if (full and state.p[2] != 0 and wordsEq(bundle, &.{ 0x00000016, 0x01000040, 0x20008A1C })) {
        state.pending_jmp_offset = 0x1FC4 - 0x1F7F;
    }
    // 1818 (kit 618): 00018410 00020000 reads 1 stream bit into s3 (ms_used, a band a pass) and jumps to
    // itself while p4 is set, its delay slots 28000012 a8551535's store and a nop: its offset is 0 (1833).
    if (full and wordsEq(bundle, &.{ 0x00018410, 0x00020000 })) {
        state.s[3] = streamBits(state, 1) orelse return;
        if (state.p[4] != 0) state.pending_jmp_offset = 0;
        return;
    }
    // 1825 (kit 620): 21510017 171000c0 40000110: s1 <- e6 - R8, R8 <- A2 (0xFFE058 and 0xFFF738; the next
    // group's first window less this one's).  No generic form.
    if (full and wordsEq(bundle, &.{ 0x21510017, 0x171000C0, 0x40000110 })) {
        state.s[1] = @truncate(@as(u64, @bitCast(sx16(state.e[6]) - sx16(state.r[8]))) & M24);
        state.r[8] = state.readA(2) & 0xFFFF;
        return;
    }
    // 1826 (kit 620): 50860004 1fc8052b ..'s e6 <- R10 + 0x10C0, the group lengths' cells; no jump, p all 0
    // or all 1, and nothing else in the 69 slots.
    if (full and wordsEq(bundle, &.{ 0x50860004, 0x1FC8052B, 0x10000000, 0, 0, 0x01000000 })) {
        state.e[6] = (state.r[10] +% 0x10C0) & 0xFFFF;
        return;
    }
    // 1821: 00000019 0002a370 42000082 d4000900 is 00000019 0002a370 ..'s word but for w2[30:29], and arms
    // the halt deadline (kit 619's rows stop at their third store).  INFERRED: the same slots.
    if (full and wordsEq(bundle, &.{ 0x00000019, 0x0002A370, 0x42000082, 0xD4000900 }))
        return executeSlotsImpl(full, gpa, state, &.{ 0x00000019, 0x0002A370, 0x22000082, 0xD4000900 });
    // 1816 (kit 617, p1 to p8 one at a time, a sled after it): 00000817 30004008 .. jumps q + 7 with p1 clear
    // (the window joins the group before it), over 00040450 40174000's store of a new group's first window.
    if (full and state.p[1] == 0 and wordsEq(bundle, &.{ 0x00000817, 0x30004008, 0x4001C400 })) {
        state.pending_jmp_offset = 7;
    }
    if (full and (bundle.len == 3 and bundle[0] == 0x80029E76 and bundle[1] == 0x01200000 and bundle[2] == 0x80332600)) {
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        return x16Call(state, bundle);
    }
    if (full and (bundle.len == 3 and bundle[0] == 0x00029DD7 and bundle[1] == 0x37208000 and bundle[2] == 0xA0355202)) {
        state.putY(gpa, state.e[1], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[1] = (bundle[0] >> 5) & 0xFFFF;
        return x16Call(state, bundle);
    }
    // 1397 (mk174-mk176): 01768800 00580098 .. with its delay bundles (00000017 77018000 .. x17.ms, 81248eac
    // pcond) leaves A8 <- 2 * A10 (A_k = 1 << k gave 0x800; A all 0 gave 0; s / e / R inert). It lands before
    // 81248eac's pcond reads A8: silicon's p9 at 00000016 01181848 .. is 1 (R2 0 >= A8 0). Modelled at the
    // end of 01768800 00580098 ..'s bundle; which of the three words carries it, and A8 when 01768800
    // 00580098 ..'s jump (on p9) is not taken, are OPEN. 1498 (mk340, mk341): 609e1017 00000d32 6001e004
    // never jumps and writes e4 and R1 <- (R12 + 0x13C2) & 0xFFFF (0x13C2 = w0[26:11]; R12 0xFFFF gave
    // 0x13C1; e7 inert), whatever p.  1499 (mk340, mk344): on p6 it also jumps to q + 7: kit 340's dumps fit
    // + 7, + 13 or + 14 only, and mk338's forward frame read 0xFFFF, which + 7 .. + 9 give.
    if (full and (wordsEq(bundle, &.{ 0x609E1017, 0x00000D32, 0x6001E004 }))) {
        const v = (state.r[12] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
        state.e[4] = v;
        state.r[1] = v;
        if (state.p[6] != 0) state.pending_jmp_offset = 7;
        return;
    }
    // 1562 (kits 411, 412): x18 00000018 46a40004 17000a0c a4001004 loads A8 <- Y:[e2] (old e2; 0x520 from
    // Y:[0x200]), writes e2 <- R2 - 0xA (16 bits; R2 0 / 0x100 / 0x3002 / 0x1122) and jumps on p8 (p_k = bit
    // 3 of k alone jumped) to q + w1[29:18] = q + 0x1A9 (the partial frame lands in R2's store), x19's jump
    // field.  Fields of the loads and the - 0xA OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004 }))) {
        const y = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
        state.e[2] = (state.r[2] -% 0xA) & 0xFFFF;
        state.setA(8, y);
        if (state.p[8] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return;
    }
    // 1563 (kits 411, 412): x19 10000019 1b880318 00020000 ec000001 writes R2 <- R2 + e6 (16 bits, two seed
    // sets) and jumps on p3 (p_k = bit 0 / 1 of k jumped, bits 2 / 3 did not) to q + w1[29:18] = q + 0x6E2
    // (000000ef a0201058), 1562's field.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10000019, 0x1B880318, 0x00020000, 0xEC000001 }))) {
        state.r[2] = (state.r[2] +% state.e[6]) & 0xFFFF;
        if (state.p[3] != 0) state.pending_jmp_offset = @intCast((bundle[1] >> 18) & 0xFFF);
        return;
    }
    // 1565 (kit 365, ck38): x02 00000002 0002a010 0000e0a6 1c000000 0000480c 70021800 also steps e8 down by
    // one (0x1080 -> 0x107F, 0x900 -> 0x8FF), after the generic handler; its s1 and e2 loads read unwritten
    // cells there (OPEN).  Only that word.
    const w000000020002a010 = full and (wordsEq(bundle, &.{ 0x00000002, 0x0002A010, 0x0000E0A6, 0x1C000000, 0x0000480C, 0x70021800 }));
    // 1566 (kits 365, 411 - 413): x02's w1 / w2 carry x19mac's multiply.  With op w1[13:11] = 4 and w1[17] =
    // 1, e<w1[6:3]> <- low16(s<w2[8:5]> * s<w2[4:1]>), read before the bundle's writes (00000002 0002a010 ..:
    // e2 <- s5 * s3, 0x1CC9 / 0x521 from two seed sets).
    const x02_mul: ?u32 = if (bundle.len == 6 and bundle[0] & 0x1F == 2 and (bundle[1] >> 11) & 7 == 4 and (bundle[1] >> 17) & 1 == 1 and (bundle[1] >> 3) & 0xF != 0) blk: {
        const xs: u32 = (bundle[2] >> 5) & 0xF;
        const ys: u32 = (bundle[2] >> 1) & 0xF;
        const x: i64 = if (xs == 0) 0 else sx24(state.s[xs]);
        const y: i64 = if (ys == 0) 0 else sx24(state.s[ys]);
        break :blk @as(u32, @truncate(@as(u64, @bitCast(x * y)))) & 0xFFFF;
    } else null;
    // 1569 (kits 360, 365, 413, ck37, ck38): its p<w2[16:13]> is (product != 0), not 1: every kit row
    // (nonzero s5 * s3) set 00000002 0002a010 ..'s p7, the route's zero product left it 0 at 000254d3 23000d00 and 2bad8cd2 30580000.
    if (x02_mul) |v| {
        late.set.insert(.x02_mul);
        late.x02_mul = v;
        late.w000000020002a010 = w000000020002a010;
    }
    if (w000000020002a010) {
        late.set.insert(.w000000020002a010);
    }
    // 1567 (kits 411, 412): x19 10000019 082c0010 00000200 64240000 also loads e2 <- Y:[e2] (0x520 from
    // Y:[0x200] with 402's presets, R 0 / 0x100), after the generic handler. Only that word.
    const w10000019_y: ?u32 = if (full and (wordsEq(bundle, &.{ 0x10000019, 0x082C0010, 0x00000200, 0x64240000 }))) (state.getY(state.e[2]) orelse 0) & 0xFFFF else null;
    if (w10000019_y) |v| {
        late.set.insert(.w10000019_y);
        late.v.w10000019_y = v;
    }
    // 1568 (kit 414, ck38): x17 00000017 00028039 61915008 also loads e2 <- Y:[e5] (0x550 from Y:[0x500] with
    // 402's presets, R 0 / 0x100; the route's 0x400 at 42ed6047), after the generic handler.  Only that word.
    const w00000017_y: ?u32 = if (full and (wordsEq(bundle, &.{ 0x00000017, 0x00028039, 0x61915008 }))) (state.getY(state.e[5]) orelse 0) & 0xFFFF else null;
    if (w00000017_y) |v| {
        late.set.insert(.w00000017_y);
        late.v.w00000017_y = v;
    }
    // 1485 (mk329, mk330), 1570 (kits 415, 416): 00000003 00000000 0798e000 1860000c 0002c000 00200120 writes
    // p7 <- (old A12 != 1): 0 for A12 = 1 alone among 0, 2-5, 7, 8, 0x11, 0x101, 0xC00, 0xC01, 0x880, 0x881,
    // 0x7FFF-0x8001, 0xFFFE, 0xFFFF; X:[A12] and R12 do not move it.  Its A fn w2[26:22] = 30 is x - i on
    // x03.agu (1225), so i = 1 (inferred); no other p moves.  Only that word.
    const w00000003_p7: ?u8 = if (full and (wordsEq(bundle, &.{ 0x00000003, 0, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120 })))
        @intFromBool(state.readA(12) & 0xFFFF != 1)
    else
        null;
    if (w00000003_p7) |v| {
        late.set.insert(.w00000003_p7);
        late.v.w00000003_p7 = v;
    }
    // 1572 (kit 417): a run of words words, each measured alone on two seed sets and with 402's presets, p
    // all 0 and all 1.  Their jumps (00200016 04005000 .., 00200016 03005000 .. at p all 1) are OPEN. x19
    // 00007ff9 00540005 05010001 0c560000: e5 <- #h[20:5] (0x3FF), A10 <- A12. 1769 (ck149): and
    // Y:[e<w3[28:25]>] <- s1 (8014206b found 0x12, the first channel's exponent, at Y:0x13C9 = e6; the source
    // is INFERRED: s1 alone held it).
    if (full and (wordsEq(bundle, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 }))) {
        const a12 = state.readA(12);
        try state.putY(gpa, state.e[(bundle[3] >> 25) & 0xF], state.s[1] & 0xFFFF);
        state.e[5] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(10, a12);
        return;
    }
    // 80000015 a96aa882, 050098f5 a80aa800 and 050098f5 a60aa800: e<S[16:13]> (e5) <- e - 1 and p<S[28:25]>
    // (p4, p4, p3) <- (new e > 0, signed 16; only positive counts measured), after the generic handler (0xC2E
    // / 050098f5 a60aa800's s1 <- 0 is generic); 80000015 a96aa882 also loads s1 <- X:[A10] (0x7A0 from 402's X:[0xA00]).
    const x15_step = full and (wordsEq(bundle, &.{ 0x80000015, 0xA96AA882 }) or
        wordsEq(bundle, &.{ 0x050098F5, 0xA80AA800 }) or
        wordsEq(bundle, &.{ 0x050098F5, 0xA60AA800 }));
    const w80000015_x: ?u32 = if (full and (x15_step and bundle[0] == 0x80000015)) (state.getX(state.readA(10)) orelse 0) & M24 else null;
    if (x15_step) {
        late.set.insert(.x15_step);
        late.v.w80000015_x = w80000015_x;
    }
    // x19 00000019 20040004 1ed10521 0a040000: A8 <- A8 + 1 (0x281 / 0x141 / 0x801), where the generic
    // handler wrote 0.
    const w00000019_a8: ?u32 = if (full and (wordsEq(bundle, &.{ 0x00000019, 0x20040004, 0x1ED10521, 0x0A040000 }))) state.readA(8) else null;
    if (w00000019_a8) |v| {
        late.set.insert(.w00000019_a8);
        late.v.w00000019_a8 = v;
    }
    // 12227916 00545500 e61a2830 also writes e5 <- #h[20:5] (0x13C8), after the generic handler (its s1 <-
    // X:[A8] and s5 <- s3 + 3 x17 already has).
    const w12227916 = full and (wordsEq(bundle, &.{ 0x12227916, 0x00545500, 0xE61A2830 }));
    if (w12227916) {
        late.set.insert(.w12227916);
    }
    // x16 0e207ff6 00251230 e2560000: s1 <- Y:[e2] (0x520 from 402's Y:[0x200]), s2 <- 0, e2 <- #h[20:5]
    // (0x3FF); no jump at p all 1.
    if (full and (wordsEq(bundle, &.{ 0x0E207FF6, 0x00251230, 0xE2560000 }))) {
        state.s[1] = sx16To24((state.getY(state.e[2]) orelse 0) & 0xFFFF);
        state.s[2] = 0;
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        return;
    }
    // 1500 (mk342 - mk344): x03 00000003 07880000 1dc90000 20200000 0000c838 31a18020 loads Y:[e4] into s7
    // (sign-extended), R4 and A4 (16 bits) and sets p8 (only e4 of e1..e15 addressed it; silicon's program
    // read 0x480 from x17's Y:0x14E4 there).  On p6 it jumps to q + 0x1E2 (mk343); A4 and p8 were seen
    // written then too, s7 and R4 are assumed alike.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 }))) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.s[7] = if (y & 0x8000 != 0) y | 0xFF0000 else y;
        state.r[4] = y;
        state.setA(4, y);
        state.p[8] = 1;
        if (state.p[6] != 0) state.pending_jmp_offset = 0x1E2;
        return;
    }
    // 1501 (mk345): x18 1ca00018 0013e306 80000000 a006002b writes s3 <- s5, s5 <- 0 and A12 <- A12 + 1,
    // whatever p, and never jumps.  A memory access through A12 (its post-increment suggests one) is OPEN:
    // none is modelled.
    if (full and (wordsEq(bundle, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B }))) {
        state.s[3] = state.s[5];
        state.s[5] = 0;
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        return;
    }
    // 1502 (mk346): 5405db10 e00c5a9a writes s3 <- s5 and e4 <- 0x2ED8 (h[20:5], the same from both seed
    // sets), whatever p, and never jumps.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x5405DB10, 0xE00C5A9A }))) {
        state.s[3] = state.s[5];
        state.e[4] = (bundle[0] >> 5) & 0xFFFF;
        return;
    }
    // 1503 (mk349, mk350): 10946890 4016010b writes A4 <- Y:[e4] (e4 read first; only e4 of e1..e15 addressed
    // it) and e4 <- R3 + 0x10B1, whatever p, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10946890, 0x4016010B }))) {
        const y = (state.getY(state.e[4]) orelse 0) & 0xFFFF;
        state.e[4] = (state.r[3] +% 0x10B1) & 0xFFFF;
        state.setA(4, y);
        return;
    }
    // 1504 (mk349, mk350): 8016310b writes e8 and A12 <- Y:[e8] (only e8 addressed it; the shifted seeds'
    // Y:0x900 0xFE1B landed in both), whatever p, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{0x8016310B}))) {
        const y = (state.getY(state.e[8]) orelse 0) & 0xFFFF;
        state.e[8] = y;
        state.setA(12, y);
        return;
    }
    // 1508 (mk361, mk362): 82cd2ff2 b2d03002 never jumps and writes e6 <- e6 - 1, A5 <- R9 and e7 <- R9 + e15
    // (16 bits; gen.py and shifted seeds).  1516 (mk368): p9 is the counter test on the new e6, signed 16
    // bits > 0 (e6 2 -> 1 and 0x8000 -> 0x7FFF set it; 1 -> 0, 0 -> 0xFFFF and 0xFFFF -> 0xFFFE clear it),
    // whatever p.
    if (full and (wordsEq(bundle, &.{ 0x82CD2FF2, 0xB2D03002 }))) {
        const r9 = state.r[9];
        state.e[7] = (r9 +% state.e[15]) & 0xFFFF;
        state.e[6] = (state.e[6] -% 1) & 0xFFFF;
        state.setA(5, r9);
        state.p[9] = @intFromBool(sx16(state.e[6]) > 0);
        return;
    }
    // 1509 (mk362): 00000010 ba040200 sets p1 from any p and never jumps (p8 set included).  1550 (kit 399,
    // ck29-ck31): p1 <- (e13 != 0): e13 0 clears it, the loop's exit at pass 47.  e13 vs R13 (equal in the
    // kit) is OPEN.
    if (full and (wordsEq(bundle, &.{ 0x00000010, 0xBA040200 }))) {
        state.p[1] = @intFromBool(state.e[13] != 0);
        return;
    }
    // 1512 (mk363): the x15 words of the band tails step an e down and set a p, from p all clear (gen.py and
    // shifted seeds; their s loads are OPEN): 80000015 a36ee900 80000015 a36ee900 p1, e13; c0000015 a56d5100
    // c0000015 a56d5100 p2, e10; c0000015 a36d5100 c0000015 a36d5100 p1, e10.  Both seed sets left a positive
    // count; p is read as count > 0, the counter rule (OPEN at 0 and below).
    if (full) {
        // 1770: they load s2 <- X:[A<{S[2:0], head[31:30]}>], 1766's fields: the first of the mid /
        // side pair (INFERRED: silicon's channels are its sum and difference).
        const t1512 = [_]struct { w: [2]u32, p: u8, e: u8, a: u8 }{
            .{ .w = .{ 0x80000015, 0xA36EE900 }, .p = 1, .e = 13, .a = 2 },
            .{ .w = .{ 0xC0000015, 0xA56D5100 }, .p = 2, .e = 10, .a = 3 },
            .{ .w = .{ 0xC0000015, 0xA36D5100 }, .p = 1, .e = 10, .a = 3 },
        };
        inline for (t1512) |t| if (wordsEq(bundle, &t.w)) {
            state.s[2] = (state.readX(state.readA(t.a)) orelse 0) & M24;
            state.e[t.e] = (state.e[t.e] -% 1) & 0xFFFF;
            state.p[t.p] = @intFromBool(sx16(state.e[t.e]) > 0);
            return;
        };
        // 1766: 40000015 a36a2181 and c0000015 a36a2403, the same count (e4, p1) of the two loops that put
        // the block in time order (x swapped with x + 0x200, then reversed), load s<S[10:7]> <- X:[A<{S[2:0],
        // head[31:30]}>]: s3 / A5 and s8 / A15.  INFERRED from the fields and the order 42400019 08028000 ..
        // reads.
        const l1766 = [_]struct { w: [2]u32, s: u8, a: u8 }{
            .{ .w = .{ 0x40000015, 0xA36A2181 }, .s = 3, .a = 5 },
            .{ .w = .{ 0xC0000015, 0xA36A2403 }, .s = 8, .a = 15 },
        };
        inline for (l1766) |t| if (wordsEq(bundle, &t.w)) {
            state.s[t.s] = (state.readX(state.readA(t.a)) orelse 0) & M24;
            state.e[4] = (state.e[4] -% 1) & 0xFFFF;
            state.p[1] = @intFromBool(sx16(state.e[4]) > 0);
            return;
        };
    }
    // 1507 (mk361): 002001d6 13402040 a1aba700 writes e13 and R13 <- e13 - 1 (16 bits; gen.py and shifted
    // seeds, p all 0) and nothing else the census frame reads. 1548 (kit 397): its sibling 001801d6 00002160
    // a18aeb00 writes R7 <- e12 and keeps e12 (two seed sets).  Both read e<S2[24:21]> and write
    // R<S2[16:13]>.  1553 (kit 403): 002001d6 08002040 a0e2a700 writes R5 <- e7 + 1 (16 bits, 0xFFFF -> 0)
    // and keeps e7.  So S1[27:24] picks the step (0 copy, 3 -1, 8 +1) and S1[28] the e write-back (002001d6
    // 13402040 .. only). Other S1 values, and whether these fields hold beyond these three words, are OPEN.
    const x16_er = full and (wordsEq(bundle, &.{ 0x002001D6, 0x13402040, 0xA1ABA700 }) or
        wordsEq(bundle, &.{ 0x001801D6, 0x00002160, 0xA18AEB00 }) or
        wordsEq(bundle, &.{ 0x002001D6, 0x08002040, 0xA0E2A700 }));
    if (x16_er) {
        const ei: u32 = (bundle[2] >> 21) & 0xF;
        const v: u32 = switch ((bundle[1] >> 24) & 0xF) {
            3 => state.e[ei] -% 1,
            8 => state.e[ei] +% 1,
            else => state.e[ei],
        } & 0xFFFF;
        if ((bundle[1] >> 28) & 1 == 1) state.e[ei] = v;
        state.r[(bundle[2] >> 13) & 0xF] = v;
        return;
    }
    // 1494 (mk336, mk337): 10808017 20000000 417e4611 jumps on p9 (p9 alone of p1..p15) and otherwise writes
    // A1 <- A1 + R8 and nothing else (gen.py and shifted seeds). 1496 (mk338, mk339): taken it jumps to q -
    // 0x207 (relative: q 0x3E00 and 0x3C00 alike), writing nothing kit 337 read. 1594 (kit 453): x16 80000136
    // 82140000 40004080 writes A1 <- A1 + R2 (old R2) and R2 <- 9, nothing else, on two seed sets, p all 0 /
    // 1 and the route; no jump.  Also e1 <- 9 (kit 453's dump has no e1; ck55 e1 0x12A9 at 80000136 82140000
    // ..'s arrival, ck58 9 at 07c00012 22084000's). 1600 (kits 458-460): x19 06600019 08088d00 00028218
    // 62118000 writes s3 <- sx16(Y:[e1]) (planted Y at e1's seed read back; 458 / 459's values were stale Y),
    // R1 <- R2 + 5 and A3 <- A3 - 1, nothing else seen, no jump, p unread.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x06600019, 0x08088D00, 0x00028218, 0x62118000 }))) {
        const y = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        const r2 = state.r[2];
        state.s[3] = sx16To24(y);
        state.r[1] = (r2 +% 5) & 0xFFFF;
        state.setA(3, (state.readA(3) -% 1) & 0xFFFF);
        return;
    }
    // 1601 (kits 461, 462): x17 b4000017 b802a016 c0026081 writes s8 <- X:[A13] (read before the step), A13
    // <- A13 + 1, e2 <- e2 - 1 and p1 <- (new e2 > 0); e2 1 -> 0 gave p1 = 0, 0x8000 -> 0x7FFF gave 1 (> 0
    // against != 0 is OPEN).  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0xB4000017, 0xB802A016, 0xC0026081 }))) {
        const a13 = state.readA(13);
        state.s[8] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return;
    }
    // 1602 (kits 463, 464, ck61): x17 094118d7 4002a001 d0106000 writes s8 <- X:[A2] (read before the step),
    // A2 <- A2 - 1 and s2 <- s8 << s3 (1749).  No jump, p unread.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x094118D7, 0x4002A001, 0xD0106000 }))) {
        const a2 = state.readA(2);
        state.s[2] = shift1749(state.s[8], state.s[3]);
        state.s[8] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return;
    }
    // 1603 (kit 465): x17 b54418d7 a002a006 d0005001 writes s4 <- X:[A13] (before the step), A13 <- A13 + 1,
    // s8 <- s8 << s3; 094218d7 4002a001 c8105400 writes s5 <- X:[A2] (before the step), A2 <- A2 - 1, s4 <-
    // s4 << s3 (1749; p all 0 / 1; no jump).  Only those words, like 1601 / 1602.
    if (full and (wordsEq(bundle, &.{ 0xB54418D7, 0xA002A006, 0xD0005001 }))) {
        const a13 = state.readA(13);
        state.s[4] = (state.getX(a13) orelse 0) & M24;
        state.setA(13, (a13 +% 1) & 0xFFFF);
        state.s[8] = shift1749(state.s[8], state.s[3]);
        return;
    }
    if (full and (wordsEq(bundle, &.{ 0x094218D7, 0x4002A001, 0xC8105400 }))) {
        const a2 = state.readA(2);
        state.s[4] = shift1749(state.s[4], state.s[3]);
        state.s[5] = (state.getX(a2) orelse 0) & M24;
        state.setA(2, (a2 -% 1) & 0xFFFF);
        return;
    }
    // 1604 (kit 465): x19 c6600019 080a8d01 00011008 60528000 writes s3 <- X:[A7], A3 <- A5 and R1 <- R2 + 2,
    // nothing else seen, no jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0xC6600019, 0x080A8D01, 0x00011008, 0x60528000 }))) {
        const x7 = (state.getX(state.readA(7)) orelse 0) & M24;
        const a5 = state.readA(5);
        const r2 = state.r[2];
        state.s[3] = x7;
        state.setA(3, a5);
        state.r[1] = (r2 +% 2) & 0xFFFF;
        return;
    }
    // 1607 (kits 465, 466): x19 154118d9 1fc80003 80d80001 c0060000 writes s2 <- s5 << s3 (1749), X:[A12] <-
    // s8 (INFERRED: 30000012 a0060526, 8c200012 a0018541 and 8c200012 a0018521 store the other three) and A12
    // <- A12 + 1 and, on p1 alone (kit 466: only the p1 row jumped), jumps to q + sx11(w1[28:18]), the loop
    // head counting e2 into p1 (1601).  The taken path's writes are read off the fall-through rows.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000 }))) {
        const take = state.p[1] != 0;
        state.putX(gpa, state.readA(12), state.s[8] & M24) catch return RunError.OutOfMemory;
        state.s[2] = shift1749(state.s[5], state.s[3]);
        state.setA(12, (state.readA(12) +% 1) & 0xFFFF);
        if (take) {
            const f: u32 = (bundle[1] >> 18) & 0x7FF;
            state.pending_jmp_offset = @as(i32, @bitCast(f << 21)) >> 21;
        }
        return;
    }
    // 1608 (kit 467, ck65): x04 88f00004 00000500 01560000 0808000a 00182810 03404000 writes s2 <- X:[A12],
    // R1 <- Y:[e1], A11 <- A10 and e1 <- e1 + 2, operands read first; e3 is left (x17's generic put e1 + 2 in
    // e3 and Y:[e1] in e1 / s2).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x88F00004, 0x00000500, 0x01560000, 0x0808000A, 0x00182810, 0x03404000 }))) {
        const e1 = state.e[1];
        const x12 = (state.getX(state.readA(12)) orelse 0) & M24;
        const y1 = (state.getY(e1) orelse 0) & 0xFFFF;
        const a10 = state.readA(10);
        state.s[2] = x12;
        state.r[1] = y1;
        state.setA(11, a10);
        state.e[1] = (e1 +% 2) & 0xFFFF;
        return;
    }
    // 1610 (kit 467): 00000019 a000e810 .. to 80e00019 30043004 .., each only that word, operands read first;
    // both seed frames, p all 0 / 1, no jump, no p written.  "y8(e)" is Y:[e] << 8 at 24 bits (1606) and
    // "mul(a, b)" the low 24 bits of 2ab (the seeds' products fit; signed operands, and which bits a wide
    // product keeps, are OPEN).  e1 and stores are unseen by the kit.
    if (full) {
        try copyLoop1676(gpa, state, bundle);
        if (wordsEq(bundle, &.{ 0x02E00016, 0x02145560, 0xEE2DAC65 })) return;
    }
    if (full) if (aacLoops(gpa, state, bundle) catch return RunError.OutOfMemory) return;
    if (full) if (try aac1631(gpa, state, bundle)) return;
    if (full) if (try aac1643(gpa, state, bundle)) return;
    if (full and (wordsEq(bundle, &.{ 0x80000136, 0x82140000, 0x40004080 }))) {
        state.setA(1, (state.readA(1) +% state.r[2]) & 0xFFFF);
        state.r[2] = 9;
        state.e[1] = 9;
        return;
    }
    if (full and (wordsEq(bundle, &.{ 0x10808017, 0x20000000, 0x417E4611 }))) {
        if (state.p[9] != 0) {
            state.pending_jmp_offset = -0x207;
            return;
        }
        state.setA(1, (state.readA(1) +% state.r[8]) & 0xFFFF);
        return;
    }
    // 1495 (mk336, mk337): 00000017 96330060 41794408 jumps on !p4 (p4 alone) and otherwise writes e3 and s3
    // <- e3 + R4, nothing else.  1497 (mk338, mk339): taken it jumps to q - 0x21B (relative), writing nothing
    // kit 337 read.
    if (full and (wordsEq(bundle, &.{ 0x00000017, 0x96330060, 0x41794408 }))) {
        if (state.p[4] == 0) {
            state.pending_jmp_offset = -0x21B;
            return;
        }
        const v = (state.e[3] +% state.r[4]) & 0xFFFFFF;
        state.e[3] = v & 0xFFFF;
        state.s[3] = v;
        return;
    }
    // 1400, 1681 (mk179, kit 557): x03 00000003 06000000 10000000 28200000 00000000 00224000 also jumps to q
    // + 0x180 after two slots when p<w5[17:14]> = p9 is clear, as x03CondJump's rows do; no other p enters.
    // Its load runs as before.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 }))) {
        if (state.p[9] == 0) state.pending_jmp_offset = 0x180;
    }
    // 1401, 1682 (mk180, kit 557): 00e02ff8 48010004 41900001 00000200 writes s7 <- e5 and A8 <- 0x17F
    // (head[13:5]), every other s / e / R / A / p kept, and jumps to q + 0x32 after two slots when p4 is set;
    // no other p enters.
    if (full and (wordsEq(bundle, &.{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 }))) {
        state.s[7] = state.e[5];
        state.setA(8, (bundle[0] >> 5) & 0x1FF);
        if (state.p[4] != 0) state.pending_jmp_offset = 0x32;
        return;
    }
    // 1402, 1679 (mk181, mk182, kits 553, 554): x03 00000003 00300120 78012000 9a000000 00004831 30324000
    // writes s6 <- Y:[e3] sign-extended, e3 <- e4 - 1, e4 <- e3 + 1 (all read first) and p9 <- 1, no jump,
    // whatever p5, p7, p11, p15 hold.  Entered with p9 set it only completes through 1e000019 500d0603 ..
    // (1411).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 }))) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.w990281e3_bump = if (state.p[9] != 0) 2 else 1;
        state.s[6] = sx16To24(state.getY(e3) orelse 0);
        state.e[3] = (e4 -% 1) & 0xFFFF;
        state.e[4] = (e3 +% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[3]) > 0); // 1747
        return;
    }
    // 1403 (mk183): x03 190281e3 00180118 18012000 21800000 00004832 30324000, 1402's sibling: s5 <- s6, s6
    // <- Y:[e4] sign-extended (1679, kit 554), e3 <- e4 + 1, e4 <- e3 - 1 (all read first), p9 <- 1, no jump,
    // with p all clear, all set and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 }))) {
        const e3: u32 = state.e[3];
        const e4: u32 = state.e[4];
        state.s[5] = state.s[6];
        state.s[6] = sx16To24(state.getY(e4) orelse 0);
        state.e[3] = (e4 +% 1) & 0xFFFF;
        state.e[4] = (e3 -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return;
    }
    // 1411 (mk192, mk193): after 00000003 00300120 .. entered with p9 set, 990281e3 a0000119 ..'s loop only
    // completes on silicon when 1e000019 500d0603 ..'s bundle follows (990281e3 a0000119 .. then nops never
    // reaches the readout).
    if (state.w990281e3_needs_1e000019) {
        state.w990281e3_needs_1e000019 = false;
        if (!wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 })) return RunError.UnknownForm;
    }
    // 1413 (mk196): 9c000016 00850003 feb50007 (00e02ff8 48010004 ..'s second delay bundle) stores Y:[e5] <-
    // s7 and writes e8 <- s15, nothing else in the watched Y written.  1732 (kit 587): A7 <- s15 too.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x9C000016, 0x00850003, 0xFEB50007 }))) {
        state.putY(gpa, state.e[5], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[8] = state.s[15] & 0xFFFF;
        state.setA(7, state.e[8]);
        return;
    }
    // 1414 (mk197), 1429 (mk217): a2000010 be07636d (x17 read bcc #0xe, #0x16d) does e11 <- e11 - 1, e13 <-
    // e15 + R1 and p1 <- (new e11 > 0), no jump: e11 2 left p1 1, e11 1 and 0 cleared it.  Signed new e11 > 0
    // against old e11 > 1 is OPEN (they part only at 0x8000). Only that word.
    if (full and (wordsEq(bundle, &.{ 0xA2000010, 0xBE07636D }))) {
        state.e[11] = (state.e[11] -% 1) & 0xFFFF;
        state.e[13] = (state.e[15] +% state.r[1]) & 0xFFFF;
        const e11: i16 = @bitCast(@as(u16, @intCast(state.e[11])));
        state.p[1] = @intFromBool(e11 > 0);
        return;
    }
    // 1416 (mk199, mk200): 70848017 43000140 41fb4644 writes R2 <- -e10 and A9 <- old R2 + A7 (R2 0x3002 /
    // 0x1234 / 0 at e10 0x10A0, A7 0x270; 05380179 00000180 .. negates e7 the same way), and on p2 alone
    // jumps to q - 0x13 after its two slots (ladder: s9 0xB, s3 / s4 set); the other p fall through.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x70848017, 0x43000140, 0x41FB4644 }))) {
        state.setA(9, (state.r[2] +% state.readA(7)) & 0xFFFF);
        state.r[2] = (0 -% state.e[10]) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -0x13;
        return;
    }
    // 1415 (mk198): x03 078001c3 00000050 01464000 56100001 00004006 80302410 writes R2 <- s1, e10 <- s1, A3
    // <- A1 and p2 <- 1, no jump, with p all clear and the program's (either p6 / p7 order).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 }))) {
        const s1 = state.s[1];
        // 1741: the exponent goes to Y:[e10] first.  INFERRED: silicon's Y holds one for each
        // coefficient after packet 3, and this is the only word with both registers live.
        try state.putY(gpa, state.e[10], state.s[2] & 0xFFFF);
        // 1742: the table index is |s1|, as 000001c2 00000038 ..'s (kit 597).
        state.r[2] = @abs(sx24(s1)) & 0xFFFF;
        state.e[10] = state.r[2];
        state.setA(3, state.readA(1));
        // 1732 (kit 587): e12 counts down, p2 <- the new e12 > 0 signed.
        state.e[12] = (state.e[12] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[12]) > 0);
        return;
    }
    // 1408 (mk187): 0c054e17 18069200 80540300 writes A6 <- A12, e3 <- #head[20:5] (0x2A70), e4 <- e4 - 1 and
    // p9 <- 1, with p all clear and the program's.  No ladder was run, so it is taken not to jump (the
    // program falls into 00000003 00300120 ..).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x0C054E17, 0x18069200, 0x80540300 }))) {
        state.setA(6, state.readA(12));
        state.e[3] = (bundle[0] >> 5) & 0xFFFF;
        state.e[4] = (state.e[4] -% 1) & 0xFFFF;
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0); // 1747
        return;
    }
    // 1409 (mk187, mk189): 0000f800 01800018 ..'s seven syllables write s7 <- 0x1F and e3 <- Y:[e3] (0x4321 /
    // 0x5555 from known Y; 0 in kit 187) and jump to q + 0x60 (ladder: two delay bundles run), nothing else
    // moving, with the program's p.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C }))) {
        state.s[7] = 0x1F;
        state.e[3] = (state.getY(state.e[3]) orelse 0) & 0xFFFF;
        if (state.p[4] != 0) state.pending_jmp_offset = 0x60; // kit 596
        return;
    }
    // 1404 (mk184, mk185): x03 990281e3 a0000119 180d2000 1a000006 00004832 303e4000 runs steps of s5 <- s6,
    // s6 <- Y:[e3], e3 += 1, e4 -= 1, A6 += 1 (old values read): one step then p9 <- 1 when p9 is clear;
    // max(e4, 1) + 1 steps then p9 <- 0 when p9 is set (e4 0 gave 2, 2 gave 3, 0x1040 / 0x1234 gave e4 + 1).
    // The Y words are sign-extended (1679, kit 554).  Measured with e4 >= 0: a negative e4 is refused.
    if (full and (wordsEq(bundle, &.{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 }))) {
        // 1411 (mk188, mk192, mk193): after 00000003 00300120 .. / 190281e3 00180118 .. the loop runs max(E,
        // 1) steps, E the count 00000003 00300120 .. stepped, and one more if 00000003 00300120 .. saw p9
        // set.
        const bump = state.w990281e3_bump;
        state.w990281e3_bump = 0;
        if (bump == 2) state.w990281e3_needs_1e000019 = true;
        const e4 = sx16(state.e[4]);
        const n: u32 = if (bump != 0) @as(u32, @intCast(@max(e4 + 2, 1))) + bump - 1 else if (state.p[9] == 0) 1 else blk: {
            if (e4 < 0) return RunError.UnknownForm;
            break :blk @as(u32, @intCast(@max(e4, 1))) + 1;
        };
        var s5: u32 = state.s[5];
        var s6: u32 = state.s[6];
        var e3: u32 = state.e[3];
        // 1742: each step stores X:[A6++] <- s5, 1e000019 500d0603 .. one more and 4036300a the last: the
        // 1024 coefficients.  INFERRED (the kits show registers only): 84200019 08028838 .. and 1c200016
        // 00e55000 .. read them there.
        for (0..n) |i| {
            state.putX(gpa, (state.readA(6) +% @as(u32, @intCast(i))) & 0xFFFF, s5) catch return RunError.OutOfMemory;
            s5 = s6;
            s6 = sx16To24(state.getY(e3) orelse 0);
            e3 = (e3 +% 1) & 0xFFFF;
        }
        state.s[5] = s5;
        state.s[6] = s6;
        state.e[3] = e3;
        state.e[4] = (state.e[4] -% n) & 0xFFFF;
        state.setA(6, (state.readA(6) +% n) & 0xFFFF);
        // 1747 (kit 591): 0c054e17 18069200 .., 00000003 00300120 .., 190281e3 00180118 .. and this step set
        // p9 on the stepped count > 0.
        state.p[9] = @intFromBool(sx16(state.e[4]) > 0);
        return;
    }
    // 1405 (mk184): 1e000019 500d0603 00cc0000 00030030 does A6 <- A6 + 1, nothing else moving, with p all
    // clear and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 }))) {
        state.putX(gpa, state.readA(6), state.s[5]) catch return RunError.OutOfMemory; // 1742
        state.setA(6, (state.readA(6) +% 1) & 0xFFFF);
        return;
    }
    // 1406 (mk184, program reads): 86000019 00061214 09e42000 21d38000 writes e4 <- R3 + 0x13C8 (R3 0x3003
    // gave 0x43CB in the kit; R3 0 gave 0x13C8 in the program), nothing else moving, with p all clear and the
    // program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 }))) {
        state.e[4] = (state.r[3] +% 0x13C8) & 0xFFFF;
        return;
    }
    // 1433 (mk220, mk222, mk223): 84a00013 23ac6102 writes R1 <- e13 + R3 (e13 0x11F, R3 0x30: 0x14F; e5, the
    // old R1 and p do not enter).  R3 is the band index there (00000019 00040000 ..). Only that word.  1520
    // (mk373): it also writes A5 <- A1 (gen.py 0x210, shifted 0x108).
    if (full and (wordsEq(bundle, &.{ 0x84A00013, 0x23AC6102 }))) {
        state.r[1] = (state.e[13] +% state.r[3]) & 0xFFFF;
        state.setA(5, state.readA(1));
        return;
    }
    // 1434 (mk222, mk223): x00 00000d40 001c0140 28010018 80800183 40000231 4f800018 00707062 writes e1 <- e8
    // - 1, e8 <- e1 + 1 (both old), A8 <- A12 and p4 <- (new e1 > 0), and on p4 alone (before its write)
    // jumps to q + {w2[0], w1[31:18]} = q + 7 after two slots. s7 (0x10AA with the seeds, 0 with e zero) is
    // OPEN and not modelled.  Only that word. 1453: the kits' 0x2C0 was A12's seed; the program run gave
    // 0x480 = A12 at 1c007ff6 10870606 ... 1463 (kits 222, 237, 267; mk283: R12 1 and 5 both gave 1): it also
    // writes R12 <- 1, which 80980dac's pcond (R12 == 0) reads.
    if (full and (wordsEq(bundle, &.{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 }))) {
        if (state.p[4] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm; // a jump in a slot: unmeasured
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        const e1 = state.e[1];
        state.e[1] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = (e1 +% 1) & 0xFFFF;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return;
    }
    // 1437 (mk224): x03 1c833543 00000140 18008000 c0800000 00004838 30310000 writes e1 <- e1 - 1, e8 <- e8 +
    // 1 and p4 <- (new e1 > 0), and on the old p4 jumps to q + {w2[0], w1[31:18]} = q + 0 after two slots: a
    // loop on itself (prog's p: e1 0x1010 -> 0xFFFF, e8 + 0x1011, its two slot markers 0x1011 each).  s6 / s7
    // there are OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 }))) {
        if (state.p[4] != 0) {
            const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
            state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        }
        state.e[1] = (state.e[1] -% 1) & 0xFFFF;
        state.e[8] = (state.e[8] +% 1) & 0xFFFF;
        const ne1: i16 = @bitCast(@as(u16, @intCast(state.e[1])));
        state.p[4] = @intFromBool(ne1 > 0);
        return;
    }
    // 1438 (mk212, mk219), 1442 (mk227): 40054e0f a25e0961 writes R1 <- 0x2A70 (frame and program alike) and
    // e12 <- e12 + 1 (0x123 -> 0x124; kit 219's 00000017 00028039 .. was that too). Only that word.
    if (full and (wordsEq(bundle, &.{ 0x40054E0F, 0xA25E0961 }))) {
        state.r[1] = 0x2A70;
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        return;
    }
    // 1443 (mk220, mk226, mk227): 18176ef0 41860000 writes e7 <- Y[e7] and e12 <- R11 - 1 (R11 0: 0xFFFF; R11
    // 0xB0: 0xAF), no jump: e12 is the band's last line.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x18176EF0, 0x41860000 }))) {
        state.e[7] = state.getY(state.e[7]) orelse return RunError.UnknownForm;
        state.e[12] = (state.r[11] -% 1) & 0xFFFF;
        return;
    }
    // 1430 (mk220), 1444 (mk227, mk231): 00200014 b2e40f02 (x17 read a yagu) writes e7 <- e7 + 1, R2 <- old
    // e7 + 1 and s1 <- 0 (the kits' R2 carried their marker's + 1: kit 231's marker-free pass gave R2 4 from
    // Y 3, as silicon): Y:0x2869 holds band width - 1, and this makes e7 and R2 the width.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00200014, 0xB2E40F02 }))) {
        const e7 = state.e[7];
        state.e[7] = (e7 +% 1) & 0xFFFF;
        state.r[2] = (e7 +% 1) & 0xFFFF;
        state.s[1] = 0;
        return;
    }
    // 1449 (mk237 - mk239): a run of words, whole.  x03 00000003 00340108 78008000 14800000 00004834
    // 30310000 jumps to 1c833543 00000140 .. on p4; 00000d40 001c0140 .. (its first slot) and 1c833543
    // 00000140 .. (its second) jump there too, and 1c833543 00000140 .. loops on itself over d4054e10
    // e01c63b0 (e1 <- #0x2A70) and 0xB23 (e3 <- Y[e1]; the kits' s11 was their own planting value, kit 240).
    // Laid out as in the program the block ends after e9 + 1 rounds with e8 = e2 + e9 + 3 (e9 0x3FD: 0x2E70;
    // 5: 0x2A78), e1 0x2A70, e3 Y[e2], A8 A12 and p4 0; it stores nothing (kit 238) and leaves s6 = the
    // signed minimum of Y[e2 .. e8 - 1] (16-bit lines, 24-bit result: pow2 1, ramp 0x10, -1 .. -10: -8) and
    // s7 = Y[e8 - 1]; silicon's program run gave s6 = s7 = e3 = 0x1F, e8 0x2E70 at 1c007ff6 10870606 ...  How
    // the rounds count past d4054e10 e01c63b0's e1 write is OPEN, so the block is modelled by its end state;
    // with p4 clear it never ended (refused).  00000003 00340108 .. alone (1431, 1432, kits 218 .. 222): e1
    // <- e2 + 1, e8 <- e9 - 1, p4 <- (new e8 > 0), jump 13 on p4.
    if (full and (wordsEq(bundle, &.{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 }))) {
        if (state.p[4] == 0) return RunError.UnknownForm;
        const base = state.e[2];
        const end = (base +% state.e[9] +% 3) & 0xFFFF;
        var min: i32 = std.math.maxInt(i32);
        var a = base;
        while (a != end) : (a = (a +% 1) & 0xFFFF) {
            const v: i16 = @bitCast(@as(u16, @intCast(state.getY(a) orelse return RunError.UnknownForm)));
            min = @min(min, v);
        }
        state.s[6] = @as(u32, @bitCast(min)) & 0xFFFFFF;
        const last: i16 = @bitCast(@as(u16, @intCast(state.getY((end -% 1) & 0xFFFF) orelse return RunError.UnknownForm)));
        state.s[7] = @as(u32, @bitCast(@as(i32, last))) & 0xFFFFFF;
        state.e[3] = state.getY(base) orelse return RunError.UnknownForm;
        state.e[1] = 0x2A70;
        state.e[8] = end;
        state.setA(8, state.readA(12));
        state.r[12] = 1;
        state.p[4] = 0;
        state.pending_jmp_offset = 0xB24 - 0xB0E;
        state.jump_no_slot = true;
        return;
    }
    // 1469 (mk275, mk279, mk284 - mk292): 005001c3 00480008 18006000 08000000 00000000 0020c010 writes e1 <-
    // Y[e1] (0, 1, 0xFFFF loaded alike) and p3 <- 1, and on p3 (before its write) jumps to q + 0x12 ({w2[0],
    // w1[31:18]}, 1434's field; 004c0008 gave + 0x13) after two slots.  With p3 clear it falls into 5005dac6
    // .. 0d0999cb (the program's path).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 }))) {
        if (state.p[3] != 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = 0x12;
        }
        state.e[1] = (state.getY(state.e[1]) orelse 0) & 0xFFFF;
        state.p[3] = 1;
        return;
    }
    // 1470 (mk294, mk295): 42e40227 writes e1 <- e1 + 1 and R11 <- the new e1 (e1 5, R11 0x20: 6, 6), nothing
    // else.  Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x42E40227)) {
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[11] = state.e[1];
        return;
    }
    // 1471 (mk294 - mk299): 18c5daf7 c00e0000 8360040a writes e4 <- 0x2ED7 (its [20:5]; MARK 0x2ED0 gave
    // 0x2ED0), s6 <- R11 and A12 <- R11 (R11 5: 5, 5; R6, R7, R10, R12, s8, e1 and Y[0x2ED6] do not enter).
    // Only that word.
    if (full and (wordsEq(bundle, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A }))) {
        state.e[4] = 0x2ED7;
        state.s[6] = state.r[11];
        state.setA(12, state.r[11]);
        return;
    }
    // 1473 (mk294 - mk299, mk303): 00c5d899 02142000 25010016 09c63001 stores Y[e4] <- the old s6 (s6 7: 7;
    // after 18c5daf7 c00e0000 .., R11), then writes e1 <- 0x2EC4, s6 <- the old e1 and p4 <- (A12 > R6) (A12
    // 0, 1: 0; 2, 5, 0x2C0: 1 at R6 1; 1773, kit 603: A12 0x2C0 against R6 0x3006, 0x160 against 0x1166: 0;
    // e1, e4, X / Y[A12] do not enter).  Either with bit 15 set is unmeasured (signed or not): refused.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 }))) {
        const a12 = state.readA(12);
        if ((a12 | state.r[6]) & 0x8000 != 0) return RunError.UnknownForm;
        state.putY(gpa, state.e[4], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        state.s[6] = state.e[1];
        state.e[1] = 0x2EC4;
        state.p[4] = @intFromBool(a12 > state.r[6]);
        return;
    }
    // 1472 (mk294 - mk296, mk300): 1c000015 26c383a0 stores Y[e1] <- s6 (e1 0x2EC4, s6 7: 7; the pass count
    // 005001c3 00480008 .. reloads) and writes p3 <- !p4 (p4 set: 0; p3, p4 clear: 1). Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C000015, 0x26C383A0 }))) {
        state.putY(gpa, state.e[1], state.s[6] & 0xFFFF) catch return RunError.OutOfMemory;
        state.p[3] = @intFromBool(state.p[4] == 0);
        return;
    }
    // 1477 (every kit's out_a readout, kits 158 - 309): k << 28 | 01500017 40000000 400000c0
    // copies R6 <- A<head[31:28]> (A_k's seeds 0x200 + 0x10 k read back through s10 <- R6 for
    // k = 1 .. 15).  k = 0 is unmeasured.
    if (bundle.len == 3 and bundle[0] & 0x0FFFFFFF == 0x01500017 and bundle[0] >> 28 != 0 and bundle[1] == 0x40000000 and bundle[2] == 0x400000C0) {
        state.r[6] = state.readA(bundle[0] >> 28) & 0xFFFF;
        return;
    }
    // 1474 (mk305 - mk307): 618000eb jumps + 7 (two delay bundles) when p8 is clear (p all clear and p8 alone
    // clear of the program's p: taken; p8 alone set: not) and writes nothing.  Which field names p8 is OPEN.
    // Only that word. 1475 (mk305, mk306, mk308): 6040d9eb, the same form with [31:21] 0x302, jumps + 0x6CF
    // on p8 clear too ([20:5]; only_p8 ran on, every other one-p file left the frame).
    if (full and (bundle.len == 1 and (bundle[0] == 0x618000EB or bundle[0] == 0x6040D9EB))) {
        if (state.p[8] == 0) {
            if (state.pending_jmp_offset != null) return RunError.UnknownForm;
            state.pending_jmp_offset = @intCast((bundle[0] >> 5) & 0xFFFF);
        }
        return;
    }
    // 1465 (mk276): 0d0999cb writes p3 <- p3 & p8 (p8 clear: p3 1 -> 0; p8 set: no change) and nothing else.
    // Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x0D0999CB)) {
        state.p[3] &= state.p[8];
        return;
    }
    // 1464 (mk272, mk274, mk292, mk293): 9c05d895 660003c0 writes e1 <- 0x2EC4 and p3 <- !p8 (p3 + p8 alone:
    // 0; the program's p without p3: 0; p3 with p6 / p10 / p12 .. p14: 1). Only that word.
    if (full and (bundle.len == 2 and bundle[0] == 0x9C05D895 and bundle[1] == 0x660003C0)) {
        state.e[1] = 0x2EC4;
        state.p[3] = @intFromBool(state.p[8] == 0);
        return;
    }
    // 1462 (mk271): 300000f6 17065380 6e002034 reads no p and writes s6 <- e8 - R6 (R6 sign-extended: 0x1080
    // - 0 = 0x1080, 9 - -0x1C = 0x25) and s7 <- 0.  1746: read as 1d0330e3 00000018 ..'s shift of the last
    // line, s7 >> s6, which is 0 in those frames.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x300000F6, 0x17065380, 0x6E002034 }))) {
        state.s[7] = shiftRound(state.s[7], sx24(state.s[6]));
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[8]) - sx16(state.r[6]))))) & M24;
        return;
    }
    // 1460 (mk269, mk270): 00c00019 66041006 02d80000 06543000 reads no p and stores the incoming s6 at
    // X[A12] (old A12: 00000122 00000108 .. after it read the old s6 0x55 back at 0x480), then writes s6 <-
    // e3 + R6 (R6 sign-extended: 0x1F + -0x1C = 3) and A12 <- A8.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 }))) {
        state.putX(gpa, state.readA(12), state.s[6] & M24) catch return RunError.OutOfMemory;
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.setA(12, state.readA(8));
        return;
    }
    // 1461 (mk269, mk270): 00e00018 08428004 0002ac00 02040000 reads no p and writes e1 <- e1 + 1, A8 <- A8 +
    // 1 and s7 <- X[A12] (planted 0x1111 at A12 0x480, 0x3333 at 0x700; after 00c00019 66041006 .. the new
    // A12).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 }))) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[7] = x & M24;
        return;
    }
    // 1457 (mk258 - mk260), 1746 (kit 597): 1d0330e3 00000018 b0008000 8a800000 00004002 00310010 writes e3
    // <- Y[e1], s6 <- s7 >> s6 (arithmetic, rounded to nearest), e5 <- e5 - 1 and p4 <- (old e5 != 0).  With
    // p4 set and e5 not 0 it jumps to itself after the next two bundles (1459, kit 268: they run e5 + 1
    // times), so each round shifts its own line by its own exponent.  A shift below 0 passes s7 (1458, one
    // reading).  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 }))) {
        state.e[3] = state.getY(state.e[1]) orelse return RunError.UnknownForm;
        state.s[6] = shiftRound(state.s[7], sx24(state.s[6]));
        const more = state.e[5] != 0;
        if (state.p[4] != 0 and more) state.pending_jmp_offset = 0;
        state.p[4] = @intFromBool(more);
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        return;
    }
    // 1456 (mk258, the 00000122 00000108 .. fingerprint): 1c007ff6 10870606 4c000140 reads no p and writes s6
    // <- -s6 (0x623 -> 0xFFF9DD, 0x1F -> 0xFFFFE1), A12 <- A8 (seed 0x280; 0x480 in the program run) and e8
    // <- 0x3FF.  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 }))) {
        state.s[6] = (0 -% state.s[6]) & M24;
        state.setA(12, state.readA(8));
        state.e[8] = 0x3FF;
        return;
    }
    // 1455 (mk256, mk257): 10c00137 9006a800 8c080839 reads no p and writes e5 <- e8 - 1 (old e8: 0x1080 ->
    // 0x107F, 0x2800 -> 0x27FF), e8 <- 9, A8 <- A8 + 1, s6 <- e3 + R6 (0x1030 + 0x46 = 07600012 26080020; R6
    // sign-extended, kits 261 / 262: 0x1F + -0x1C = 3) and p4 <- 1 (set from clear; a condition true on every
    // input is not ruled out).  No jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x10C00137, 0x9006A800, 0x8C080839 }))) {
        state.e[5] = (state.e[8] -% 1) & 0xFFFF;
        state.e[8] = 9;
        state.setA(8, (state.readA(8) +% 1) & 0xFFFF);
        state.s[6] = @as(u32, @truncate(@as(u64, @bitCast(@as(i64, state.e[3]) + sx16(state.r[6]))))) & M24;
        state.p[4] = 1;
        return;
    }
    // 1454 (mk251 - mk255): 00000122 00000108 40000000 08300000 18182838 80004a0c reads no p and writes e1 <-
    // e1 + 1 (0x1010 -> 0x1011, 0x2A70 -> 0x2A71), R6 <- s6 + 3 (0x623 -> 0x626, 0x1F -> 0x22) and s7 <-
    // X[A12] (planted 0x2208 at A12 0x2C0 and 0x50C; A's, s, e and Y moves else kept it).  No jump.  Only
    // that word.
    if (full and (wordsEq(bundle, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C }))) {
        const x = state.getX(state.readA(12)) orelse return RunError.UnknownForm;
        state.e[1] = (state.e[1] +% 1) & 0xFFFF;
        state.r[6] = (state.s[6] +% 3) & 0xFFFF;
        state.s[7] = x & M24;
        return;
    }
    // 1424 (mk215, mk216): 00000019 00040000 ae010ee3 15201980 writes R3 <- R3 + 1 (R3 5 -> 6 under its
    // marker) and p5 <- 1, no jump.  Only that word. 1447 (mk234, mk235): it also writes e14 <- e14 - 1 (0x55
    // -> 0x54; 3 -> 2 in sequence). 1450 (mk249, mk250): and stores s3 at Y[e10] (alone: e10 0x2A73, s3 0x55;
    // after 0x1770: 0x1F at 0x2A70), the band's line 0.
    if (full and (wordsEq(bundle, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 }))) {
        state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        state.r[3] = (state.r[3] +% 1) & 0xFFFF;
        state.e[14] = (state.e[14] -% 1) & 0xFFFF;
        state.p[5] = 1;
        return;
    }
    // 1425 (mk215, mk216), 1436 (mk224): 1142a817 b20ce19c 40002c00 writes A5 <- A1 (seeds 0x210 and 0x300),
    // e12 <- e12 + 1 (0x123 -> 0x124, R 0) and p5 <- 1, no jump.  Only that word. 1448 (mk233, mk235): on p5
    // (00000019 00040000 .. sets it) e12 <- e12 + e14 + 1 (sequence: 0 + 2 + 1 = 3; e14 0x10E0: 0x10E1) and
    // e14 <- 0xFFFF; on p5 clear e12 + 1 and e14 <- e14 - 1 (0x55 -> 0x54).  p5 as the selector and the p5
    // e14 write are OPEN (one reading each). 1451 (mk247 - mk249): on p5 the e12 step is a repeat: the two
    // bundles after it run e14 + 1 times (e14 2: 3, 5: 6; e12 no part of it; p5 alone arms it), e12 + 1
    // before each round.  In the program those are 840c3592 a0128510 (e10 <- e12 + R1, A1 + 1) and 40c00748
    // (Y[e10] <- s3), so the rounds store s3 at R1 + e12 + 1 .. R1 + e12 + e14 + 1, the band's lines 1 ..
    // width - 1 (0x2A71 .. 0x2A73 for e14 2; width 6 reached 0x2A75).  Modelled as that body only: all rounds
    // but the last run here, the last through the next two bundles. 1519 (packet 0's route, whole-state
    // readouts): A5 is A1 as the repeat leaves it, so the band ends with A5 = A1 - 1 after 840c3592 a0128510
    // (silicon 0x880 / 0x87F, 0xC80 / 0xC7F), not A1 as it entered.
    if (full and (wordsEq(bundle, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 }))) {
        state.setA(5, state.readA(1));
        // 1523 (mk374): each pass steps e14 - 1 and sets p5 <- (new e14 > 0, signed 16 bits); a
        // pass repeats when p5 was set as it began, so the count lags one pass (e14 0 with p5: 2
        // passes, e14 k > 0: k + 1; p5 clear: 1).  All passes but the last run here.
        var passes: u32 = 1;
        var e14: u32 = state.e[14];
        var go = state.p[5] != 0;
        while (true) {
            e14 = (e14 -% 1) & 0xFFFF;
            if (!go) break;
            go = sx16(e14) > 0;
            passes += 1;
        }
        if (passes > 1) {
            var n = passes;
            while (n > 1) : (n -= 1) {
                state.e[12] = (state.e[12] +% 1) & 0xFFFF;
                state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
                state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
                state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
            }
            state.setA(5, state.readA(1));
        }
        state.e[12] = (state.e[12] +% 1) & 0xFFFF;
        state.e[14] = e14;
        state.p[5] = @intFromBool(sx16(e14) > 0);
        return;
    }
    // 1426 (mk215, mk216): 40c00748: nothing visible in the 69 slots, no jump. 1452 (mk244, mk245): it stores
    // s3 at Y[e10] (alone: e10 0x2A73, s3 0x55 -> 0x55).
    if (full and (bundle.len == 1 and bundle[0] == 0x40C00748)) {
        state.putY(gpa, state.e[10], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    }
    // 1427 (mk216), 1445 (mk232): 000001c0 ccf00318 .. ctl 1 (000001c0 .. 20000001 02000060 00200008
    // 00000000) writes p2 <- 0 (p prog and all 0) and R1 <- e3 (kit 216's "+ 1" was the R1 marker in its
    // slot), with its relative jump to q + sx15({w2[0], w1[31:18]}).  The program's w1 0xCCF00318 also does
    // e3 <- e3 + R2 first (R2 0x20: 0x480 -> 0x4A0, R1 0x4A0; R 0: no step; e7 4 / 9 alike), which f15-edited
    // copies (w1 0x000C0318, 0x00280318) did not: which of w1[31:18] carries it is OPEN.  s6 / s12 kept.
    // Only that x00's w0, w3 .. w6.
    if (full and (bundle.len == 7 and bundle[0] == 0x000001C0 and
        wordsEq(bundle[3..], &.{ 0x20000001, 0x02000060, 0x00200008, 0x00000000 })))
    {
        if (bundle[1] == 0xCCF00318) state.e[3] = (state.e[3] +% state.r[2]) & 0xFFFF;
        state.r[1] = state.e[3];
        state.p[2] = 0;
        const f15: u32 = (bundle[2] & 1) << 14 | bundle[1] >> 18;
        state.pending_jmp_offset = @as(i32, @bitCast(f15 << 17)) >> 17;
        return;
    }
    // 1428 (mk215, mk216), 1441 (mk227): 42ed60e7 writes R11 <- R11 + e7 (R11 0xB0, e7 4: 0xB4; the earlier
    // "+ 1" was R11's own marker), no jump.  The band's running offset. Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x42ED60E7)) {
        state.r[11] = (state.r[11] +% state.e[7]) & 0xFFFF;
        return;
    }
    // 1422 (mk215), 1435 (mk224), 1439 (mk227): 840c3592 a0128510 writes A1 <- A1 + 1 and e10 <- e12 + R1, no
    // jump, as 026003f7 4283ca00 .. (1421) does.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x840C3592, 0xA0128510 }))) {
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return;
    }
    // 1423 (mk215), 1440 (mk227): 02c02012 a0000003 writes A6 <- R1 (0 with R1 0, 0x10 with R1 0x10), no
    // jump.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x02C02012, 0xA0000003 }))) {
        state.setA(6, state.r[1] & 0xFFFF);
        return;
    }
    // 1421 (mk214), 1435 (mk224): 026003f7 4283ca00 8c0a0ac0 writes s3 <- 0x1F, A1 <- A1 + 1 and e10 <- e12 +
    // R1 (kit 214's "+ 0x20" was e12's seed 0x10C0 with R1 0; 1439, mk227: e12 0x123, R1 0x10 gave 0x133) and
    // e14 <- old e10 - 1 (1446, mk235: e10 0x10A0 -> e14 0x109F; 4 -> 3 in sequence), no jump (fifteen
    // bundles after it ran once each; e7 1 / 3 / 5 alike). In kit 212 / 213's readout frame, with the readout
    // twelve nops on, it hung whatever s / e / R held: that effect is OPEN.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 }))) {
        state.s[3] = 0x1F;
        state.setA(1, (state.readA(1) +% 1) & 0xFFFF);
        state.e[14] = (state.e[10] -% 1) & 0xFFFF;
        state.e[10] = (state.e[12] +% state.r[1]) & 0xFFFF;
        return;
    }
    // 1418 (mk203): 4c2e2107 writes s3 <- e8 - R1 (e8 0x64: R1 0 -> 0x64, R1 1 -> 0x63).  Only that word.
    if (full and (bundle.len == 1 and bundle[0] == 0x4C2E2107)) {
        state.s[3] = (state.e[8] -% state.r[1]) & M24;
        return;
    }
    // 1419 (mk203): 9c05d935 24000506 sets p2, no jump (ladder, p all clear and the program's); e13 <-
    // #head[20:5] (0x2EC9) is x17's earlier reading, not in kit 203's slots. Only that word.
    if (full and (wordsEq(bundle, &.{ 0x9C05D935, 0x24000506 }))) {
        state.e[13] = (bundle[0] >> 5) & 0xFFFF;
        state.p[2] = 1;
        return;
    }
    // 1417 (mk201, mk202): b0a07fd3 20001200 writes e9 <- #head[20:5] (0x3FE) and A1, no jump (ladder, p all
    // clear and the program's).  1518 (mk372): A1 <- A12, not the constant 0x2C0 gen.py's A12 gave (shifted
    // seeds: 0x160; packet 0's route: 0x480).
    if (full and (wordsEq(bundle, &.{ 0xB0A07FD3, 0x20001200 }))) {
        state.e[9] = (bundle[0] >> 5) & 0xFFFF;
        state.setA(1, state.readA(12));
        return;
    }
    // 1407 (mk186): 4c054e17 c037281e 81699200 writes A6 <- R3, e2 <- #head[20:5] (0x2A70), e9 <- e9 - 1 and
    // p4 <- 1, no jump, with p all clear and the program's.  Only that word.
    if (full and (wordsEq(bundle, &.{ 0x4C054E17, 0xC037281E, 0x81699200 }))) {
        state.setA(6, state.r[3] & 0xFFFF);
        state.e[2] = (bundle[0] >> 5) & 0xFFFF;
        state.e[9] = (state.e[9] -% 1) & 0xFFFF;
        // mk196: p4 <- (new e9 > 0, signed): 0x108F / 0x3FD set it, 0 and 0xFFFF clear it.
        state.p[4] = @intFromBool(sx16(state.e[9]) > 0);
        return;
    }
    const a8_1397 = full and (state.p[9] != 0 and wordsEq(bundle, &.{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004 }));
    const a8_1397_v: u32 = (2 * state.readA(10)) & 0xFFFF;
    if (a8_1397) {
        late.set.insert(.a8_1397);
        late.v.a8_1397_v = a8_1397_v;
    }
    // A0 reads 0 and writes to it have no visible effect, like R0 (silicon probe
    // 2026-11-06: lda A0 then a readback gives 0; an x19mac A0 source reads 0).
    state.setA(0, 0);
    late.set.insert(.a0);
    state.a0_prev = state.a0_now;
    state.a0_now = 0;
    const head = bundle[0];
    state.xd_pre = state.xd;
    state.x_read_last = state.x_read_now;
    state.x_read_now = false;
    state.head_imm_last = state.head_imm_now;
    state.head_imm_now = false;
    state.x_store_last = state.x_store_now;
    state.x_store_now = false;
    // 1374 (mk150): x02 00000002 00000000 0000a000 9x880000 00004001 00001800 also counts
    // e<2 * w4[2:0] + w3[31]> = e3 <- e<w3[26:23]> - 1 (x03's 349 layout; e3 0x300 -> 0x2FF, e5 0x555
    // -> e3 0x554), its R1 <- Y:[e2] as x17 has it.  That word with w3[26:23] free.
    const cnt1374 = full and (bundle.len == 6 and head == 0x00000002 and bundle[1] == 0 and bundle[2] == 0x0000A000 and
        bundle[3] & ~@as(u32, 0x07800000) == 0x90080000 and bundle[4] == 0x00004001 and bundle[5] == 0x00001800);
    const cnt1374_v: u32 = if (cnt1374) (state.e[(bundle[3] >> 23) & 0xF] -% 1) & 0xFFFF else 0;
    // 1375: with x03's p rule too (915, 922): p<w2[16:13]> = p5 <- (new count > 0, signed 16)
    // (silicon p5 0 -> 1 with the count 0x30).
    if (cnt1374) {
        late.set.insert(.cnt1374);
        late.v.cnt1374_v = cnt1374_v;
    }
    // 1394 (mk167, mk168): the x04 189dd004 0002a504 0000006a 00180000 00000000 41000000 also
    // writes e8 <- R3 as it stood before the bundle + 0x13BA (R3 0 / 0x100 / 0x3003; Y:[8] and e8
    // do not feed it), beside its R3 write.  Where 0x13BA comes from is OPEN.  Only that word.
    const x04_1394 = full and (bundle.len == 6 and head == 0x189DD004 and bundle[1] == 0x0002A504 and bundle[2] == 0x0000006A and
        bundle[3] == 0x00180000 and bundle[4] == 0 and bundle[5] == 0x41000000);
    const r3_1394: u32 = state.r[3];
    if (x04_1394) {
        late.set.insert(.x04_1394);
        late.v.r3_1394 = r3_1394;
    }
    // 1355-1357 (mk128; the cursor counts from a longer program's halts): three words that also
    // read the stream, MSB first, their other slots running as x17 has them.  Only those words.
    // 1355, 1483 (mk317, mk318): 10a6a416 02504501 60002000 reads 6 bits into s2 (getb8 after it
    // 0x8D on 12 34 56 ..; s2 = 0x03 / 0x3C / 0 from 0c40 / f000 / 03c0); 1355's 10 counted
    // three earlier words' 4 (1483).  1356: 40600034 4a000010 reads 1 bit
    // (1389: into p1, inverted; s3 takes 1).  1357: 40000016 00940004 e0100010 (getb with h[31] = 0 and S1[23:20] = 9) reads
    // S2[7:4] + 1 = 2 bits into A<2 * S1[3:0]> = A8 and e<S1[23:20]> = e9.
    const rd1355 = full and (bundle.len == 3 and head == 0x10A6A416 and bundle[1] == 0x02504501 and bundle[2] == 0x60002000);
    // 1813 (kit 616): 18952416 03304501 60002000, the same word for short windows, reads S1[23:20] + 1 = 4
    // bits into s3: max_sfb.  Its e2 is the generic's.
    const rd1813 = full and (bundle.len == 3 and head == 0x18952416 and bundle[1] == 0x03304501 and bundle[2] == 0x60002000);
    const rd1356 = full and (bundle.len == 2 and head == 0x40600034 and bundle[1] == 0x4A000010);
    const rd1357 = full and (bundle.len == 3 and head == 0x40000016 and bundle[1] == 0x00940004 and bundle[2] == 0xE0100010);
    if (rd1357) {
        const v = streamBits(state, 2) orelse return;
        state.setA(8, v);
        state.e[9] = v;
        return;
    }
    const rd_v: u32 = if (rd1355) (streamBits(state, 6) orelse return) else if (rd1813) (streamBits(state, 4) orelse return) else if (rd1356) (streamBits(state, 1) orelse return) else 0;
    if (rd1355 or rd1813 or rd1356) {
        late.set.insert(.rd1355);
        late.v.rd1355 = rd1355;
        late.v.rd1356 = rd1356;
        late.v.rd1813 = rd1813;
        late.v.rd_v = rd_v;
    }
    // 1252: 01a2f2b7 020c0000 80500604 (an x17 with an S2 of class 100) writes s<h[24:21]> = s13
    // <- A1 and nothing else; no jump, no stop (flow files).  mk18: 0102f2d7 (h[24:21] = 8,
    // h[8:5] = 6) writes s8 <- A1 the same way.  Only those two heads.
    if (full and (bundle.len == 3 and (head == 0x01A2F2B7 or head == 0x0102F2D7) and bundle[1] == 0x020C0000 and bundle[2] == 0x80500604)) {
        state.s[(head >> 21) & 0xF] = state.readA(1);
        return;
    }
    // 1270, 1273: 1ca01016 00145350 e61a2b00 and 1d201016 00145590 ea1a2b00 also write
    // e<S1[23:20]> = e1 <- #h[20:5] = 0x80 (countdowns from it make 128 passes on
    // silicon); their other slots run as x17 has them.  Only those two words.
    const e1_imm = full and (bundle.len == 3 and ((head == 0x1CA01016 and bundle[1] == 0x00145350 and bundle[2] == 0xE61A2B00) or
        (head == 0x1D201016 and bundle[1] == 0x00145590 and bundle[2] == 0xEA1A2B00)));
    if (e1_imm) {
        late.set.insert(.e1_imm);
        late.v.head = head;
    }
    // 1338 (mk58): 1d201016 00145590 ea1a2b00 (1273: e1 <- 0x80) also writes s5 <- s5 + s9 (old s9).
    // Its s9 is the mux-5 read X:[A<xi = 11>] the bundle already does: mk58's 0 was an unwritten
    // X cell, and in a longer program it loaded X:[0x19EE] = 0x6015 (silicon s9 at the next
    // bundle).  Only that word.
    const w1d201016 = full and (bundle.len == 3 and head == 0x1D201016 and bundle[1] == 0x00145590 and bundle[2] == 0xEA1A2B00);
    const s5_pre = state.s[5];
    const s9_pre = state.s[9];
    if (w1d201016) {
        late.set.insert(.w1d201016);
        late.v.s5_pre = s5_pre;
        late.v.s9_pre = s9_pre;
    }
    // mk57: 0084fc42 00000008 00000000 00200000 02562848 c0024204 also writes e1 <- the value it
    // writes R4 (0x109F under two seed sets).  mk57, mk59: 20001817 68000501 00140066 and 40041817
    // 68000581 00140066 count e9 down into p10 (e9 0x1090 -> 0x108F set it, as 1046 / 1263's
    // counters; a count reaching 0 is unmeasured).  Their other slots run as x17 has them.  Only
    // those words.
    const x02_31c = full and (bundle.len == 6 and head == 0x0084FC42 and bundle[1] == 0x00000008 and bundle[2] == 0 and
        bundle[3] == 0x00200000 and bundle[4] == 0x02562848 and bundle[5] == 0xC0024204);
    if (x02_31c) {
        late.set.insert(.x02_31c);
    }
    // mk60: c40289d6 13004000 8000000c also writes e1 <- the value it writes R8 (0x144E).  Its s9
    // stays as x17 has it: 1327's s9 <- 0x144E was a probe reading e1 through s9 (a later probe
    // that keeps s9 saw 1 -> 0 here).
    const wc40289d6 = full and (bundle.len == 3 and head == 0xC40289D6 and bundle[1] == 0x13004000 and bundle[2] == 0x8000000C);
    if (wc40289d6) {
        late.set.insert(.wc40289d6);
    }
    const e9_count = full and (bundle.len == 3 and bundle[2] == 0x00140066 and
        ((head == 0x20001817 and bundle[1] == 0x68000501) or (head == 0x40041817 and bundle[1] == 0x68000581)));
    if (e9_count) {
        late.set.insert(.e9_count);
    }
    // 1320 (mk86, provisional): the x18 00000018 c9800020 000180ee 0c000101 (e6 += 1, e11 -= 1)
    // repeats when directly after k >= 1 bundles that counted e11 down (the agu10r 00400010
    // a0076560, the 004180ee / 002180ee x18s): N = e11 on entry + k passes in all, so e11 ends at -k (k = 1, 2,
    // 3 and e11 0x10 / 0x7B..0x7D measured).  After anything else it runs once.  The mechanism
    // is OPEN.  Only that word.
    const x18_rep = full and (bundle.len == 4 and head == 0x00000018 and bundle[1] == 0xC9800020 and bundle[2] == 0x000180EE and bundle[3] == 0x0C000101);
    // 1383 (mk158): that word leaves p2 <- (e11 > 0, signed) from the e11 its last pass wrote
    // (0xFFFF, 0xFFFD, 0xFFFE gave 0; 2 gave 1), from p all set and all clear.  Declared before
    // the repeat's defer so it runs after it.  With p all set it also ran one pass more than 1320
    // gives (4 from e11 3 alone, 4 after A + B from e11 1); which p arms that is OPEN.
    if (x18_rep) {
        late.set.insert(.x18_rep);
    }
    const x18_rep_n: i64 = sx16(state.e[11]) + state.e11_dec_run;
    if (x18_rep) {
        late.set.insert(.x18_rep_b);
        late.v.x18_rep_n = x18_rep_n;
    }
    // 1348 (mk116, mk117): a0200017 60300002 80202004 also writes s1 <- R1 (R1 = 0x100 gave 0x100 after an
    // ldi #3, an ldi #0x40, a nop, and with every other register zeroed), and a following tst of A0 - 2 reads
    // R1 through 649's latch (p9 1 from R1 = 0 / 2, 0 from 3 / 0x11).  1326's + 3, in s1 and in the latch, is
    // void.  Only that word.  1664 (kit 533, mk100 .. mk102): the value is R1 + A16 (1348's A16 was 0), and
    // A16 takes it too (0x3001 + 0x55 = 0x3056): on the route A16 0 and R1 2 give the A16 = 2 that 43e00019
    // 08010000 .. puts in s15.  With p all 1 the words after it did not run (OPEN).
    const s1_r1p3 = full and (bundle.len == 3 and head == 0xA0200017 and bundle[1] == 0x60300002 and bundle[2] == 0x80202004);
    const s1_r1_v: u32 = (state.r[1] +% state.readA(16)) & 0xFFFF;
    if (s1_r1p3) {
        late.set.insert(.s1_r1p3);
        late.v.s1_r1_v = s1_r1_v;
    }
    // 1334, 1352, 1674, 1678, 1792: the saves of a flag.  9c.5dxxx 20.38c00 and its sisters store s<k>
    // at Y:[e1], load e1 with the next cell and write s<k> <- !p<m>, k = h[24:21], m = w1[14:11], p
    // read before the word.  Measured for s4 and s5 (kits 542, 545, 546); s15's five and s2's one
    // from the packet dumps: Y:0x2EAB, 0x2EAA, 0x2EAD, 0x2EAC, 0x2EA9 are !p2, !p4, !p1, !p3, !p5 and
    // Y:0x2E8B !p1 (0 for packets 0 to 2, 1 1 1 1 0 and 1 from packet 3 on).  Only those words.
    const not_p: ?u32 = if (full and savesFlag(bundle)) @intFromBool(state.p[(bundle[1] >> 11) & 0xF] == 0) else null;
    if (not_p) |v| {
        late.set.insert(.not_p);
        late.v.not_p = v;
        late.v.head = head;
    }
    // 1811 (kits 611, 616): 04000019 00044400 00000008 27b00000 writes p2 <- (R2 == 0), R2 read before the
    // word's own load (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF): 1488's form, h[31:25] = 2. 0 is a short-window
    // packet.
    const p2_1811: ?u8 = if (full and wordsEq(bundle, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 })) @intFromBool(state.r[2] & 0xFFFF == 0) else null;
    if (p2_1811) |v| {
        late.set.insert(.p2_1811);
        late.v.p2_1811 = v;
    }
    // 1793 (kit 611, ck170): 2c000019 00060c16 .. also writes p6 <- (A8 != 8), 1784's form: 8 is w3[4:0],
    // w2[31], p6 w1[12:9].  A8 alone moved it.  Only that word.
    const p6_1793: ?u8 = if (full and wordsEq(bundle, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 })) @intFromBool(state.readA(8) & 0xFFFF != 8) else null;
    if (p6_1793) |v| {
        late.set.insert(.p6_1793);
        late.v.p6_1793 = v;
    }
    // 1323: 1c629618 08010a42 c0030082 06000001 writes p4 <- 1 from all-zero and
    // seeded registers, p all 0 and all 1, p1..p3 untouched; x17's slots changed nothing.  It
    // may be a compare true in every measured frame: OPEN.  Only that word.
    const x18_p4 = full and (bundle.len == 4 and head == 0x1C629618 and bundle[1] == 0x08010A42 and bundle[2] == 0xC0030082 and bundle[3] == 0x06000001);
    if (x18_p4) {
        late.set.insert(.x18_p4);
    }
    // mk67: 00000018 48800010 000380c4 04000001 (e1 -= 1, e2 += 1) also writes p1 <- (new e1 > 0,
    // signed 16): set from e1 = 2, clear from 1 and 0.  Its other slots run as x17 has them.
    const x18_cnt = full and (bundle.len == 4 and head == 0x00000018 and bundle[1] == 0x48800010 and bundle[2] == 0x000380C4 and bundle[3] == 0x04000001);
    if (x18_cnt) {
        late.set.insert(.x18_cnt);
    }
    // mk66: 80000003 20000009 07402000 8a980008 0000c004 041c0100 also writes p1 <- 0, R3 <- e1 and
    // e9 <- e5 - 1, reading the old values (two seed sets, p all 1 and all 0).  Its other slots run
    // as x17 has them.  Only that word.
    const p1clr = full and (bundle.len == 6 and head == 0x80000003 and bundle[1] == 0x20000009 and bundle[2] == 0x07402000 and
        bundle[3] == 0x8A980008 and bundle[4] == 0x0000C004 and bundle[5] == 0x041C0100);
    const p1clr_e1 = state.e[1];
    const p1clr_e5 = state.e[5];
    // 1552 (kits 365, 401, 402, ck32): 0a000019 081c0068 xxxxxxxx 75600000 (w2 0x200, 0x100, 0x600 alike)
    // also loads e13 <- Y:[e10] (not R-indexed; 0x400 on the loop's first exit).  Which fields name e13 / e10
    // (w1[6:3], head[27:24]?) is OPEN; so is its p10 / p13 set (1 in kit 401 from loads of 0 and 0xCC3D, 0 in
    // kit 365 from 0 and in kit 402 from 0x5A0). 1555 (kit 365): 00e268d6 02845006 e10aa400 also writes A12
    // <- #head[20:5] (0x1346, both seed sets) and e8 <- e8 + 1.  Fields OPEN (A<2*S1[2:0] + head[31]>, 1549's
    // e form, and S2[24:21] = 8?); its s7 write reads stale memory.  Only that word.
    const eaf = full and (wordsEq(bundle, &.{ 0x00E268D6, 0x02845006, 0xE10AA400 }));
    if (eaf) {
        late.set.insert(.eaf);
    }
    // 1556 (kit 404, ck34-ck35): 08856819 00004502 b801f103 89d20001 clears p7 from p all 1 (two seed sets;
    // on the route silicon's p7 is 0 from there on).  Its condition, and its e4 / s7 writes (stale loads in
    // the kits), are OPEN.  Only that word. 1576 (kits 421-427): p7 <- (sx16(A4) < 4), replacing 1556's
    // clear: A4 = 0..3, 0x8000 and 0xFFFF set it, 4..0xF, 0x10, 0x240 and 0x7FFF clear it, from the route
    // frame and from seeds. 1574 (kit 423): it also loads s7 <- Y:[old e4] (sign-extended 16 bits as 1572's
    // loads; 0x123, 0x111 and 0 measured).  p7 does not follow that load (kits 421-423). 1577 (kit 430): x12
    // 10a00012 ae902006 also steps e<S[24:21]> = e4 down by 1 and sets p<S[28:25]> = p7 (0x3FF -> 0x3FE, p7 0
    // -> 1); p7 <- sx16(e4) > 0 as 1572's x15 steps, only the positive case measured.  Only that word.
    const c9 = full and (bundle.len == 2 and bundle[0] == 0x10A00012 and bundle[1] == 0xAE902006);
    if (c9) {
        late.set.insert(.c9);
    }
    // 1578 (kits 431, 432): 005001d7 8002a060 c0005401 loads s5 <- X:[A12] and steps neither e4 nor A12
    // (x17's generic x17 read stepped both); its p6 is the generic one.  Only that word. 1582 (kits 437,
    // 438): x17 60a739d7 0d000500 000e0010 and x04 609e4004 0044053a 60180000 20000000 00000000 03040000
    // write e4 <- R<h[30:27]> + #h[26:11] as 1353's x04 (R12 + 0x14E7 = 0x44F3 / 0x26B3, R12 + 0x13C8 =
    // 0x43D4 / 0x2594 under two seed sets).  609e4004 0044053a .. also loads A12 <- Y:[old e4] and leaves e3
    // (x17's generic slot wrote it); 60a739d7 0d000500 .. sets p7 from p all 0 (its condition OPEN; p all 1
    // keeps it).  609e4004 0044053a ..'s jump from p all 0 is OPEN.  Only those words.
    const e6w = full and (bundle.len == 3 and bundle[0] == 0x60A739D7 and bundle[1] == 0x0D000500 and bundle[2] == 0x000E0010);
    const efw = full and (bundle.len == 6 and bundle[0] == 0x609E4004 and bundle[1] == 0x0044053A and bundle[2] == 0x60180000 and bundle[3] == 0x20000000 and bundle[4] == 0 and bundle[5] == 0x03040000);
    const e4_ri: u32 = (state.r[(bundle[0] >> 27) & 0xF] +% ((bundle[0] >> 11) & 0xFFFF)) & 0xFFFF;
    const ef_e3: u32 = state.e[3];
    const ef_p7: u8 = state.p[7];
    const ef_y: u32 = if (efw) (state.getY(state.e[4]) orelse 0) & 0xFFFF else 0;
    if (e6w or efw) {
        late.set.insert(.e6w);
        late.v.e4_ri = e4_ri;
        late.v.e6w = e6w;
        late.v.ef_e3 = ef_e3;
        late.v.ef_p7 = ef_p7;
        late.v.ef_y = ef_y;
        late.v.efw = efw;
    }
    // 1584 (kit 439): bcc 61966890 46160000 writes R3 and A12 <- s5 (0x523 / 0x291); x03 00000003 00000000
    // 8694e000 0800000c 0004c000 00200120 loads A10 <- Y:[e1] and sets p7 <- (that value != 0) (kit 474: Y
    // planted at e1 gave A10 = 0x0A01 / 0x0D01 and p7 = 1 under every frame; ck76: the route's Y:[0x14E7] = 0
    // left A10 = 0, p7 = 0; "> 0" OPEN); x16 00021fd6 07000006 00010a00 writes A12 <- #h[20:5] = 0x10FE
    // beside its jump.  Only those words.
    const w46 = full and (bundle.len == 2 and bundle[0] == 0x61966890 and bundle[1] == 0x46160000);
    const w4a = full and (bundle.len == 6 and bundle[0] == 0x00000003 and bundle[1] == 0 and bundle[2] == 0x8694E000 and bundle[3] == 0x0800000C and bundle[4] == 0x0004C000 and bundle[5] == 0x00200120);
    const w50 = full and (bundle.len == 3 and bundle[0] == 0x00021FD6 and bundle[1] == 0x07000006 and bundle[2] == 0x00010A00);
    const w4x_s5: u32 = state.s[5];
    const w4x_y: u32 = if (w4a) (state.getY(state.e[1]) orelse 0) & 0xFFFF else 0;
    // 1648 (kits 508, 509, ck110): 00000003 00000000 ..'s p7 is (A12 != 0), not the load's: p7 = 1 for every
    // Y:[e1] (0 included) and 0 only with A12 zeroed; the route's 61966890 46160000 zeroes A12, so both
    // passes fall through 00021fd6 07000006 ...  "!= 0" against "> 0" OPEN.
    const w4x_a12: u32 = state.readA(12);
    if (w46 or w4a or w50) {
        late.set.insert(.w46);
        late.v.w46 = w46;
        late.v.w4a = w4a;
        late.v.w4x_a12 = w4x_a12;
        late.v.w4x_s5 = w4x_s5;
        late.v.w4x_y = w4x_y;
        late.v.w50 = w50;
    }
    // 1587 (kits 437, 441): x02 000101c2 00000000 0000e000 00080000 00000808 c0000024 leaves p7 = 0 from p
    // all 0 and all 1 (x17's generic p write set it).  Only that word.
    const e9w = full and (bundle.len == 6 and bundle[0] == 0x000101C2 and bundle[1] == 0 and bundle[2] == 0x0000E000 and bundle[3] == 0x00080000 and bundle[4] == 0x00000808 and bundle[5] == 0xC0000024);
    if (e9w) {
        late.set.insert(.e9w);
    }
    // 1579 (kit 433): 3282ad57 9802a076 c6044d01 also loads s3 <- X:[old A12] beside the generic e4 -= 1, A12
    // += 1 (0x111 at X:[0x2C0], 0x5B45 at X:[0x160]).  1756 (kit 599): and s5 <- max(s5, the old s3), signed:
    // a block's running peak.  Only that word.
    const dc = full and (bundle.len == 3 and bundle[0] == 0x3282AD57 and bundle[1] == 0x9802A076 and bundle[2] == 0xC6044D01);
    const dc_x: u32 = if (dc) (state.getX(state.readA(12)) orelse 0) & M24 else 0;
    const dc_max: u32 = @as(u32, @bitCast(@max(sx24(state.s[5]), sx24(state.s[3])))) & M24;
    if (dc) {
        late.set.insert(.dc);
        late.v.dc_max = dc_max;
        late.v.dc_x = dc_x;
    }
    const cb = full and (bundle.len == 3 and bundle[0] == 0x005001D7 and bundle[1] == 0x8002A060 and bundle[2] == 0xC0005401);
    const cb_e4: u32 = state.e[4];
    const cb_a12: u32 = state.readA(12);
    const cb_x: u32 = if (cb) (state.getX(cb_a12) orelse 0) & M24 else 0;
    if (cb) {
        late.set.insert(.cb);
        late.v.cb_a12 = cb_a12;
        late.v.cb_e4 = cb_e4;
        late.v.cb_x = cb_x;
    }
    const w08856819 = full and (wordsEq(bundle, &.{ 0x08856819, 0x00004502, 0xB801F103, 0x89D20001 }));
    // 1575 (kits 404, 419, 424): its e4 is R1 + 0x10AD, not the generic immediate: route R1 = 0
    // 0x10AD, seed A (R1 = 0x3001) 0x40AE, seed B (0x1111) 0x21BE, whatever e4 was.
    const w08856819_y: u32 = if (w08856819) sx16To24((state.getY(state.e[4]) orelse 0) & 0xFFFF) else 0;
    const w08856819_r1: u32 = state.r[1];
    const w08856819_a4: i32 = @as(i16, @bitCast(@as(u16, @truncate(state.readA(4)))));
    if (w08856819) {
        late.set.insert(.w08856819);
        late.v.w08856819_a4 = w08856819_a4;
        late.v.w08856819_r1 = w08856819_r1;
        late.v.w08856819_y = w08856819_y;
    }
    const w0a000019 = full and (bundle.len == 4 and bundle[0] == 0x0A000019 and bundle[1] == 0x081C0068 and bundle[3] == 0x75600000);
    const w0a000019_y: u32 = if (w0a000019) (state.getY(state.e[10]) orelse 0) & 0xFFFF else 0;
    if (w0a000019) {
        late.set.insert(.w0a000019);
        late.v.w0a000019_y = w0a000019_y;
    }
    if (p1clr) {
        late.set.insert(.p1clr);
        late.v.p1clr_e1 = p1clr_e1;
        late.v.p1clr_e5 = p1clr_e5;
    }
    // mk61-mk64 and a measured p10 / e9 progression (1283): an x17 with S2[31:24] = 0x61 also jumps to q +
    // sx10(S2[23:14]) on p<S1[6:3]> after two delay slots, the jump 1007-1009 measured on an x17ld row (two
    // loops: -14 and -7 on p10); loops of this shape count e9 into p10 in their bodies, so the jump runs the
    // body until e9 reaches 0.  Its other slots run as x17 has them. 1595 (kit 454): 84a29db3 62240303 also
    // writes A7 <- A1 (x17's generic left A7); 1596: 14402492 a0100001 writes e2 <- e4 (x17's generic wrote
    // another value).  Both on two seed sets, p all 0 / 1.  Only those words.
    const a7_1595 = full and (wordsEq(bundle, &.{ 0x84A29DB3, 0x62240303 }));
    const a1_1595: u32 = state.readA(1);
    if (a7_1595) {
        late.set.insert(.a7_1595);
        late.v.a1_1595 = a1_1595;
    }
    const e2_1596 = full and (wordsEq(bundle, &.{ 0x14402492, 0xA0100001 }));
    const e4_1596: u32 = state.e[4];
    if (e2_1596) {
        late.set.insert(.e2_1596);
        late.v.e4_1596 = e4_1596;
    }
    // 1605 (kit 465): 8c200012 a0018541 / 8c200012 a0018541 / a0018521 also step A3 <- A3 - 1 (x17's generic
    // left A3), both seed frames, p all 0 / 1.  Only those words.
    const a3_1605 = full and (wordsEq(bundle, &.{ 0x8C200012, 0xA0018541 }) or wordsEq(bundle, &.{ 0x8C200012, 0xA0018521 }));
    const a3_1605_v: u32 = if (a3_1605) (state.readA(3) -% 1) & 0xFFFF else 0;
    if (a3_1605) {
        late.set.insert(.a3_1605);
        late.v.a3_1605_v = a3_1605_v;
    }
    // 1606 (kit 465): x18 00800018 32243005 00000000 4222b800 and x19 10002019 a4020800 08003000 44528000
    // load s4 <- Y:[e1] << 8 / s1 <- Y:[e2] << 8 at 24 bits (planted 0x0A01 gave 0x0A0100); x17's generic
    // took Y[7:0] << 8 (597 / 685's rule, whose readbacks may have seen only the low 16 bits: OPEN).  Only
    // those words.
    const s4_1606 = full and (wordsEq(bundle, &.{ 0x00800018, 0x32243005, 0x00000000, 0x4222B800 }));
    const s4_1606_v: u32 = if (s4_1606) ((state.getY(state.e[1]) orelse 0) & 0xFFFF) << 8 & M24 else 0;
    if (s4_1606) {
        late.set.insert(.s4_1606);
        late.v.s4_1606_v = s4_1606_v;
    }
    const s1_1606 = full and (wordsEq(bundle, &.{ 0x10002019, 0xA4020800, 0x08003000, 0x44528000 }));
    const s1_1606_v: u32 = if (s1_1606) ((state.getY(state.e[2]) orelse 0) & 0xFFFF) << 8 & M24 else 0;
    if (s1_1606) {
        late.set.insert(.s1_1606);
        late.v.s1_1606_v = s1_1606_v;
    }
    // 1609 (kit 467, ck62): x03 00000003 00002008 014e0a42 08202407 00040b40 30200130 also writes s5:s6 <- 2
    // * s1 * s2 (1759, kit 601) and A9 <- A7 + 2 (A7 read first) and, beside its R4 / A7 / s8 loads, e1 <-
    // Y:[e1] (ck62: e1 0x1E04 at the bundle, 0x80 = Y:[0x1E04] after).  Only that word.
    const w00000003_1609 = full and (wordsEq(bundle, &.{ 0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130 }));
    const a9_1609: u32 = if (w00000003_1609) (state.readA(7) +% 2) & 0xFFFF else 0;
    const e1_1609: u32 = if (w00000003_1609) (state.getY(state.e[1]) orelse 0) & 0xFFFF else 0;
    const m_1609: i64 = if (w00000003_1609) mul1748(state.s[1], state.s[2]) else 0;
    if (w00000003_1609) {
        late.set.insert(.w00000003_1609);
        late.v.a9_1609 = a9_1609;
        late.v.e1_1609 = e1_1609;
        late.v.m_1609 = m_1609;
    }
    // 1612 (kit 468, ck67): words x17's generic mostly gets right, patched after it.  Operands read
    // first; both seed frames, p all 0 / 1.  Only those words.
    //   00000002 00002000 ..: e2 -= 1, p1 <- (new e2 > 0, signed 16; "!= 0" OPEN) (the generic left both); s5:s4 <-
    //           2 * s3 * s7 (1748).
    //   00000003 df802119 ..: s7:s6 <- 2 * s1 * s7 (1748), e3 += 1, A14 += 1, A4 kept (the generic stepped it); its
    //           back-jump to 4035700a on p all 1 is the generic's.
    //   80600018 72343004 ..: s3 <- Y:[e3] << 8 at 24 bits (the generic, 601's MAC, kept Y[7:0]).
    //   10003004 4000ed00 ..: A9 <- A6, s2 <- s2:s4 + 2 * s3 * s7 (1759).  00000002 00000110 ..: e2 += 1.
    //   98f00004 00000501 ..: s2 <- X:[A11], e3 <- R3 + 0x1E00, A14 <- A17 (kit 470), e1 kept (ck68: the generic
    //           also put R3 + 0x1E00 in e1).
    //   30f09064 00000500 ..: s5 <- X:[A2], s8 <- s8 >> 1 (arithmetic), and the generic's e2 value goes to e3
    //           with e2 kept.
    const w0000000200002000_1612 = full and wordsEq(bundle, &.{ 0x00000002, 0x00002000, 0x00082A6E, 0x01000004, 0x00126A09, 0x00004A00 });
    const w00000003_1612 = full and wordsEq(bundle, &.{ 0x00000003, 0xDF802119, 0x181C0E2E, 0x1800000E, 0x00000300, 0x001C4000 });
    const w10003004_1612 = full and wordsEq(bundle, &.{ 0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800 });
    const w0000000200000110_1612 = full and wordsEq(bundle, &.{ 0x00000002, 0x00000110, 0x008C0000, 0x10380005, 0x00102820, 0xC1004A00 });
    const w98f00004_1612 = full and wordsEq(bundle, &.{ 0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000 });
    const w30f09064_1612 = full and wordsEq(bundle, &.{ 0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086 });
    const w80600018_1612 = full and wordsEq(bundle, &.{ 0x80600018, 0x72343004, 0x32300006, 0xE60481D6 });
    const any_1612 = w80600018_1612 or w0000000200002000_1612 or w00000003_1612 or w10003004_1612 or w0000000200000110_1612 or w98f00004_1612 or w30f09064_1612;
    const e2_1612: u32 = state.e[2];
    const e3_1612: u32 = state.e[3];
    const a4_1612: u32 = state.readA(4);
    const a14_1612: u32 = state.readA(14);
    const v_1612: u32 = if (!any_1612) 0 else if (w10003004_1612) state.readA(6) else if (w80600018_1612) y8_1610(state, e3_1612) else if (w98f00004_1612) (state.getX(state.readA(11)) orelse 0) & M24 else if (w30f09064_1612) (state.getX(state.readA(2)) orelse 0) & M24 else 0;
    const r3_1612: u32 = state.r[3];
    const e1_1612: u32 = state.e[1];
    const a17_1612: u32 = state.readA(17);
    const s8_1612: u32 = if (w30f09064_1612) @as(u32, @bitCast(sx24(state.s[8]) >> 1)) & M24 else 0;
    const m_1748: i64 = if (w00000003_1612) mul1748(state.s[1], state.s[7]) else if (w0000000200002000_1612) mul1748(state.s[3], state.s[7]) else if (w10003004_1612) pair1748(state, 2, 4) + mul1748(state.s[3], state.s[7]) else 0;
    if (any_1612) {
        late.set.insert(.any_1612);
        late.v.a14_1612 = a14_1612;
        late.v.a17_1612 = a17_1612;
        late.v.a4_1612 = a4_1612;
        late.v.e1_1612 = e1_1612;
        late.v.e2_1612 = e2_1612;
        late.v.e3_1612 = e3_1612;
        late.v.m_1748 = m_1748;
        late.v.r3_1612 = r3_1612;
        late.v.s8_1612 = s8_1612;
        late.v.v_1612 = v_1612;
        late.v.w0000000200000110_1612 = w0000000200000110_1612;
        late.v.w0000000200002000_1612 = w0000000200002000_1612;
        late.v.w00000003_1612 = w00000003_1612;
        late.v.w10003004_1612 = w10003004_1612;
        late.v.w80600018_1612 = w80600018_1612;
        late.v.w98f00004_1612 = w98f00004_1612;
    }
    const p1614: ?Patch1614 = if (full) (patch1614(gpa, state, bundle) catch return RunError.OutOfMemory) else null;
    if (p1614) |v| {
        late.set.insert(.p1614);
        late.v.p1614 = v;
    }
    // 1626 (kit 475, 1622's counter rule): 40000003 00000000 ..'s e1 count writes p7 <- (new e1 > 0), signed
    // 16-bit, as 00200019 12543003 ..'s e3 does; the generic left p7 at 1 past zero.  Only that word.
    const w40000003 = full and wordsEq(bundle, &.{ 0x40000003, 0x00000000, 0x0140E000, 0x80800401, 0x00046820, 0x00140102 });
    if (w40000003) {
        late.set.insert(.w40000003);
    }
    // 1636 (ck97): 00000003 00000002 ..'s e8 count likewise (the same x03 counter form, p<w2[16:13]> = p7);
    // the generic left p7 set past zero and the 00000003 00000002 ....10000012 a0020575 loop ran away.
    // INFERRED from 1626.
    const w0000000300000002 = full and wordsEq(bundle, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x04002008, 0x0004683C, 0x00140102 });
    if (w0000000300000002) {
        late.set.insert(.w0000000300000002);
    }
    const x17_jump = bundle.len == 3 and head & 0x1F == 0x17 and bundle[2] >> 24 == 0x61;
    if (x17_jump) {
        late.set.insert(.x17_jump);
    }
    // mk55: 840410f6 00f50300 f7428020 writes s3 <- s11 << 2, e15 <- e10 and A1 <- #h[20:5] =
    // 0x2087, under two seed sets and a third state (s3 = 4 from s11 = 1).  (s10 + s12) << 1
    // fits the same three points; s11 << 2 is taken as the simpler.  Only that word.
    if (full and (bundle.len == 3 and head == 0x840410F6 and bundle[1] == 0x00F50300 and bundle[2] == 0xF7428020)) {
        const s11 = state.s[11];
        const e10 = state.e[10];
        state.s[3] = (s11 << 2) & M24;
        state.e[15] = e10;
        state.setA(1, (head >> 5) & 0xFFFF);
        return;
    }
    // 1297: 44dfb076 007610b0 e0d60000 writes e7 <- #h[20:5] = 0xFD83 and s6 <- 0, nothing else,
    // under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x44DFB076 and bundle[1] == 0x007610B0 and bundle[2] == 0xE0D60000)) {
        state.e[7] = (head >> 5) & 0xFFFF;
        state.s[6] = 0;
        return;
    }
    // mk43, mk45: 9c85d055 20838c00 stores Y:[e1] <- s4 (16 bits), then e1 <- #h[20:5] = 0x2E82
    // and s4 <- !p1 (1678, kit 546).  Only that word.
    if (full and (bundle.len == 2 and head == 0x9C85D055 and bundle[1] == 0x20838C00)) {
        state.putY(gpa, state.e[1], state.s[4] & 0xFFFF) catch return RunError.OutOfMemory;
        state.e[1] = (head >> 5) & 0xFFFF;
        state.s[4] = @intFromBool(state.p[1] == 0);
        return;
    }
    // mk45: 428215af 20838202 writes s4 <- R1 and e2 <- #h[20:5] = 0x10AD, under two seed sets. 1313 (mk77):
    // it first stores Y:[e1] <- s4 (16 bits, the old s4: 0x123 at e1 = 40000005), as 9c85d055 20838c00 does.
    // Only that word.
    if (full and (bundle.len == 2 and head == 0x428215AF and bundle[1] == 0x20838202)) {
        state.putY(gpa, state.e[1], state.s[4] & 0xFFFF) catch return RunError.OutOfMemory;
        state.s[4] = state.r[1];
        state.e[2] = (head >> 5) & 0xFFFF;
        return;
    }
    // 1292: 80000076 13000004 92000005 writes s9 <- s9 << 8 and e9 <- 3, under two seed sets.
    if (full and (bundle.len == 3 and head == 0x80000076 and bundle[1] == 0x13000004 and bundle[2] == 0x92000005)) {
        state.s[9] = (state.s[9] << 8) & M24;
        state.e[9] = 3;
        return;
    }
    // 1291: 2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 writes s4 <- R5 + 1 and
    // e9 <- s11 (16 bits), under two seed sets.  Only that word.
    if (full and (bundle.len == 6 and head == 0x2D0001C3 and bundle[1] == 0x000001C8 and bundle[2] == 0x0640C000 and
        bundle[3] == 0x50000000 and bundle[4] == 0x0000C820 and bundle[5] == 0xA1702810))
    {
        const r5 = state.r[5];
        const s11 = state.s[11];
        state.s[4] = (r5 +% 1) & M24;
        state.e[9] = s11 & 0xFFFF;
        return;
    }
    // mk39: 000001d7 2003005b 70045a0a writes e6 <- s8 (16 bits) and nothing else, under two seed
    // sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x000001D7 and bundle[1] == 0x2003005B and bundle[2] == 0x70045A0A)) {
        state.e[6] = state.s[8] & 0xFFFF;
        return;
    }
    // mk40: 3e9fb2d6 17040004 96000144 writes s4 <- e8, s11 <- s11 | s4, e8 <- #h[20:5] = 0xFD96,
    // all reading the old values, under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x3E9FB2D6 and bundle[1] == 0x17040004 and bundle[2] == 0x96000144)) {
        const e8 = state.e[8];
        const s4 = state.s[4];
        state.s[4] = e8;
        state.s[11] = (state.s[11] | s4) & M24;
        state.e[8] = 0xFD96;
        return;
    }
    // 1286: 3e02f230 e02014c3 writes s8 <- s8 | s1 and e6 <- #h[20:5] = 0x1791, under four
    // seed sets.  Only that word.
    if (full and (bundle.len == 2 and head == 0x3E02F230 and bundle[1] == 0xE02014C3)) {
        state.s[8] = (state.s[8] | state.s[1]) & M24;
        state.e[6] = 0x1791;
        return;
    }
    // 1285: 00800036 36006000 00004638 writes s3 <- 0 and s4 <- 1 and nothing else, under two
    // seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x00800036 and bundle[1] == 0x36006000 and bundle[2] == 0x00004638)) {
        state.s[3] = 0;
        state.s[4] = 1;
        return;
    }
    // 1282: be0411d6 140504a0 d3400200 writes s4 <- s9 | s10 and nothing else (0x423 -> 0xB23,
    // 0xFFED44 -> 0xFFFDFB; s9 = 0, s10 = 4 gave s4 = 4).  Only that word.
    if (full and (bundle.len == 3 and head == 0xBE0411D6 and bundle[1] == 0x140504A0 and bundle[2] == 0xD3400200)) {
        state.s[4] = (state.s[9] | state.s[10]) & M24;
        return;
    }
    // mk31: 42226ff7 003c001e 8566960a writes s1 <- e6 (old), e6 <- #h[20:5] = 0x137F and
    // A1 <- R8, under two seed sets.  Only that word.
    if (full and (bundle.len == 3 and head == 0x42226FF7 and bundle[1] == 0x003C001E and bundle[2] == 0x8566960A)) {
        const e6 = state.e[6];
        state.s[1] = e6;
        state.e[6] = 0x137F;
        state.setA(1, state.r[8]);
        return;
    }
    // mk20, mk28, mk30, mk31: 30003019 9a205505 48683602 8e000000 writes s10 <- s10 << 2 and
    // e10 <- R6 + 6 under every seed set.  Its s9 result is OPEN (0x1A25 in most kits, -0x81 in
    // one, 0 -> 0 in another run): left unwritten.  Only that word.
    if (full and (bundle.len == 4 and head == 0x30003019 and bundle[1] == 0x9A205505 and bundle[2] == 0x48683602 and bundle[3] == 0x8E000000)) {
        state.s[10] = (state.s[10] << 2) & M24;
        state.e[10] = (state.r[6] +% 6) & 0xFFFF;
        return;
    }
    // 1263: ad0101d7 180020a5 c2010040 (an x17 with an S2 of class 110) counts e1 down: s2 <- s1,
    // e1 <- e1 - 1, A11 <- A11 + 1, p10 <- (the new e1, signed 16-bit) > 0 (0x7F7 / 0x7FFF set
    // it, 0 / 0xFFFF clear it).  Only that word.
    if (full and (bundle.len == 3 and head == 0xAD0101D7 and bundle[1] == 0x180020A5 and bundle[2] == 0xC2010040)) {
        const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
        state.s[2] = state.s[1];
        state.e[1] = e1;
        state.setA(11, state.readA(11) +% 1);
        state.p[10] = @intFromBool(e1 != 0 and e1 & 0x8000 == 0);
        return;
    }
    // 1106: the 6-syllable word below sets e3 <- R1 and s4:s5 <- 2 * s3 * s4 (1759) on top of what its
    // form does.  Only that word.
    const is_x02_e2 = full and (wordsEq(bundle, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 }));
    const r1_pre = state.r[1];
    const m_1759: i64 = if (is_x02_e2) mul1748(state.s[3], state.s[4]) else 0;
    if (is_x02_e2) {
        late.set.insert(.is_x02_e2);
        late.v.m_1759 = m_1759;
        late.v.r1_pre = r1_pre;
    }
    // 1157, 1158: x18.min s5, s5, s0 and x18.min s4, s4, s0 (class 011 code 0x26) also set p1,
    // whatever s5 / s4 and p held.  The field naming p1 is OPEN.  Only those words.
    const sets_p1 = full and (wordsEq(bundle, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 }) or
        wordsEq(bundle, &.{ 0x4C000018, 0x00010400, 0x00004010, 0x61D53805 }));
    if (sets_p1) {
        late.set.insert(.sets_p1);
    }
    // 1110, 1112: the 6-syllable word below also counts e5 down, sets p7 <- (new e5 > 0, signed
    // 16), like 922's counter without the jump, and e2 <- R3 + 1 (old e2 and R4 not read).
    // Only that word.
    const is_x03_s2 = full and (wordsEq(bundle, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 }));
    const e5_pre = state.e[5];
    const e2_1559 = (state.r[3] +% 1) & 0xFFFF;
    // 1111: the word below walks e9 <- e3 + R3 (operands read first) on top of its form's
    // effects.  Only that word.
    const is_x18_e9 = full and (wordsEq(bundle, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 }));
    const e9_1555 = (state.e[3] +% state.r[3]) & 0xFFFF;
    if (is_x18_e9) {
        late.set.insert(.is_x18_e9);
        late.v.e9_1555 = e9_1555;
    }
    // 1116: the 7-syllable word below counts e5 down, sets p3 <- (new e5 > 0, signed 16) and steps A7 by
    // one, beside its form's s3 <- 8; the ctl 0x0F transfer still reads the old p3.  Where it
    // goes with p3 set is OPEN (1117: outside a kit's loaded P), so play keeps 987's park.
    const is_x00_7 = full and (wordsEq(bundle, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 }));
    const a7_c5e = (state.readA(7) +% 1) & 0xFFFF;
    // 1534 (ck17, mk383): that ctl 0x0F transfer is 00004000 00340000 ..'s jump to q + w1[28:18] on the old
    // p3 (x03's offset field); with it the route leaves c0000003 20000001 ..'s loop with silicon's A7 = 1 and
    // e5 = 0xFFFD.  The other ctl 0x0F words keep 987's park.
    const w00004000_jump = is_x00_7 and state.p[3] != 0;
    if (is_x00_7) {
        late.set.insert(.is_x00_7);
        late.v.a7_c5e = a7_c5e;
        late.v.e5_pre = e5_pre;
        late.v.w00004000_jump = w00004000_jump;
    }
    if (is_x03_s2) {
        late.set.insert(.is_x03_s2);
        late.v.e2_1559 = e2_1559;
        late.v.e5_pre = e5_pre;
    }

    // Low5 0x10 bundles share value/mask across bcc/ystm/agu10r; isa.classify
    // returns the first match.  Discriminate by the S class before falling
    // through to the generic classifier.
    const low5: u32 = head & 0x1F;
    // 1800 (1070): c682ad45 is s5 <- max(s5, s1), signed (kit 613), the peak of the scan before a scaled
    // pass.  Only that word.
    if (bundle.len == 1 and head == 0xC682AD45) {
        state.s[5] = peak1800(state);
        return;
    }
    // 1125, 1126: c0400668 changes no register, p or Y word and falls through (to
    // the next word).  1379 (mk151, mk153): after the e6 count of 00000018 88c00050 800380d9
    // 06000000 it jumps back 8 syllables (to that count) while the count left e6 > 0 (signed 16),
    // with one delay slot run on each taken branch (e6 0 / 1 / 3: 1 / 1 / 3 passes, 0 / 0 / 2 slot
    // runs); 1125's frame, with no count before it, fell through with e6 = 0x1060.  Which p or
    // latch carries the count's flag is OPEN.  Only that word.
    // mk155: after 00023a97 0086ca00 80030300 (e6 <- 0x2F, from a 0x30 field), the loop instead
    // ran 0x30 passes and left e6 = 0xFFFF: that word arms a pass count of e6 + 1, which the
    // branch counts down in place of the e6 test.
    if (bundle.len == 1 and head == 0xC0400668) {
        const in_loop = state.loop1379_count > 0 or state.loop1379_seen;
        const taken = if (state.loop1379_count > 0) blk: {
            state.loop1379_count -= 1;
            break :blk state.loop1379_count > 0;
        } else state.loop1379;
        if (taken) {
            state.pending_jmp_offset = -8;
            state.jump_one_slot = true;
            state.slot1381 = true;
        } else if (in_loop) {
            // 1381: leaving the loop stores the last read once more at e3, without a step (0x31
            // cells from 0x30 passes on silicon; kit 154's slot_nop: 4 cells, e3 + 3).
            state.putY(gpa, state.e[3], state.s[1] & 0xFFFF) catch return RunError.OutOfMemory;
        }
        // 1380 (mk156): p5 ends the loop cleared (1 -> 0, armed or not; no other p moved): written
        // with the branch's decision here, after an e6 count or an arm only (1125's c0400668 alone
        // moved no p).  Which field names p5 is OPEN.
        if (in_loop) state.p[5] = @intFromBool(taken);
        state.loop1379 = false;
        state.loop1379_seen = false;
        return;
    }
    const cnt1379 = bundle.len == 4 and head == 0x00000018 and bundle[1] == 0x88C00050 and bundle[2] == 0x800380D9 and bundle[3] == 0x06000000;
    if (cnt1379) {
        late.set.insert(.cnt1379);
    }
    const arm1379 = bundle.len == 3 and head == 0x00023A97 and bundle[1] == 0x0086CA00 and bundle[2] == 0x80030300;
    if (arm1379) {
        late.set.insert(.arm1379);
    }
    // 1127-1131: 10000016 00000391 61fee001 writes e2 <- e2 - R2 (operands read first)
    // and jumps to q - 5 after two delay bundles if p2 (only p2 of p1..p15 decides); no p
    // moves.  Only that word.
    if (wordsEq(bundle, &.{ 0x10000016, 0x00000391, 0x61FEE001 })) {
        if (state.p[2] != 0) state.pending_jmp_offset = -5;
        state.e[2] = (state.e[2] -% state.r[2]) & 0xFFFF;
        return;
    }
    // 1132, 1133: the x18 words 00000018 c9800020 (004180ee / 002180ee / 000180ee) 0c000101
    // step e6 += 1 and e11 -= 1 and set p2, from p clear and on both seed sets.  Every result
    // was positive, so p2 may be a test on one: other signs are refused.  Only those words.
    if (bundle.len == 4 and bundle[0] == 0x00000018 and bundle[1] == 0xC9800020 and bundle[3] == 0x0C000101 and
        (bundle[2] == 0x004180EE or bundle[2] == 0x002180EE or bundle[2] == 0x000180EE))
    {
        const e6n: u32 = (state.e[6] +% 1) & 0xFFFF;
        const e11n: u32 = (state.e[11] -% 1) & 0xFFFF;
        // 1383 (mk158): the 000180ee word measured e11 down through 0 to negative; its p2 is set
        // in executeSlots' x18_rep defer.
        const c_word = bundle[2] == 0x000180EE;
        if (sx16(e6n) <= 0 or (!c_word and sx16(e11n) <= 0)) return RunError.UnknownForm;
        state.e[6] = e6n;
        state.e[11] = e11n;
        state.p[2] = 1;
        return;
    }
    // 1132, 1133: 300001d6 00a04306 60002103 writes e12 <- e6 + R6 and sets p2; both measured sums were
    // positive.  1726 (ck146): a sum of 0 sets it too, for 00000017 56000180 .. falls through after it; a
    // negative sum is refused.  Only that word.
    if (wordsEq(bundle, &.{ 0x300001D6, 0x00A04306, 0x60002103 })) {
        const v: u32 = (state.e[6] +% state.r[6]) & 0xFFFF;
        if (sx16(v) < 0) return RunError.UnknownForm;
        state.e[12] = v;
        state.p[2] = 1;
        return;
    }
    // 1482 (mk316): cea294d4 0a400759, c0a294b4 42000043's form, reads no stream bit (getb8 after it: 0x12);
    // A7 <- #0x14A6 and s5 <- e2, p1 .. p15 kept on streams 00 / ff and p all 0 / 1.  The X:[A7] <- s5 store
    // (sign-extended 24) and p0 write are unread: OPEN.
    if (wordsEq(bundle, &.{ 0xCEA294D4, 0x0A400759 })) {
        try state.putX(gpa, state.readA(7), sx16To24(state.s[5] & 0xFFFF));
        state.s[5] = state.e[2];
        state.setA(7, 0x14A6);
        return;
    }
    // 1132, 1133: e848e1ac, ragu0c with R dest 13 and slot 2: R13 <- A14 - R4 (fn 3)
    // and p2 <- the result > 0 signed, 0's taken from execRagu0c's own compare (1725: R13 = 0xC
    // gives p2 = 1 in ck146; 1132's results were negative).
    if (bundle.len == 1 and head == 0xE848E1AC) {
        const v: u32 = aguXrEval(3, state.readA(14), state.r[4]) & 0xFFFF;
        state.r[13] = v;
        state.p[2] = @intFromBool(sx16(v) > 0);
        return;
    }
    // 1134, 1135: 3801e017 00003d90 61ff2004 steps R7 -= 0x3C (measured from 0x3007
    // only) and jumps to q - 4 on p2 (p1, p3, p4 alone fall through, p5..p15 alone unrun; all
    // clear falls through).  Delay slots unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 })) {
        state.r[7] = (state.r[7] -% 0x3C) & 0xFFFF;
        if (state.p[2] != 0) state.pending_jmp_offset = -4;
        return;
    }
    // 1136, 1137: 00000ff9 00240000 17010993 04000000 loads e2 <- 0x7F, steps e9 -= 1
    // and writes p2 <- (new e9 > 0, signed 16), the loop counter 10000016 00000391 61fee001's jump reads.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 })) {
        const e9n: u32 = (state.e[9] -% 1) & 0xFFFF;
        state.e[2] = 0x7F;
        state.e[9] = e9n;
        state.p[2] = @intFromBool(sx16(e9n) > 0);
        return;
    }
    // 1138, 1140: the 7-syllable word below clears s4, s6, s7, A4 and R9, writes e2 <- e3 - 1 and
    // sets p9, on both seed sets.  Only that word.
    if (wordsEq(bundle, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 })) {
        state.e[2] = (state.e[3] -% 1) & 0xFFFF;
        state.s[4] = 0;
        state.s[6] = 0;
        state.s[7] = 0;
        state.setA(4, 0);
        state.r[9] = 0;
        state.p[9] = 1;
        return;
    }
    // 1138, 1140: 40171012 2bad8cd2 copies R8 into s4, e8 and R13 and sets p5.  Both
    // measured R8 were positive; how s takes a negative one is OPEN, so that is refused.
    if (wordsEq(bundle, &.{ 0x40171012, 0x2BAD8CD2 })) {
        const v: u32 = state.r[8] & 0xFFFF;
        if (v & 0x8000 != 0) return RunError.UnknownForm;
        state.s[4] = v;
        state.e[8] = v;
        state.r[13] = v;
        state.p[5] = 1;
        return;
    }
    // 1142, 1143: the x00 bundle below jumps to q + 0x6EF on p3 (relative: W 0x2000 and 0x2100;
    // only p3 of p1..p8 alone takes it; delay slots unmeasured, fact 94's two); clears s1, s4,
    // s6 and e6; s8 <- low 16 bits of s7 * s8 and s7 <- bits 31:24 of it (both seed sets
    // positive); p1 <- 1, p8 <- 0.  1145: R8 and e1 <- Y:[0] (the R slot's index-0 read, 516;
    // 3 and 0x5A5B stored just before were read back).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 })) {
        const y0: u32 = (state.getY(0) orelse 0) & 0xFFFF;
        const a: u64 = state.s[7] & M24;
        const b: u64 = state.s[8] & M24;
        if (a & 0x800000 != 0 or b & 0x800000 != 0) return RunError.UnknownForm;
        const prod: u64 = a * b;
        if (state.p[3] != 0) state.pending_jmp_offset = 0x6EF;
        state.s[1] = 0;
        state.s[4] = 0;
        state.s[6] = 0;
        state.e[6] = 0;
        state.s[8] = @intCast(prod & 0xFFFF);
        state.s[7] = @intCast((prod >> 24) & 0xFF);
        state.e[1] = y0;
        state.r[8] = y0;
        state.p[1] = 1;
        state.p[8] = 0;
        return;
    }
    // 1398 (mk177): 00000016 01181848 80012800 clears R3; every other s / e / R / A and p kept, with p all
    // clear, all set and the program's.  A Y / X side effect is OPEN. 1399 (mk178): it also jumps to q + 0x94
    // after two slots when p9 is set (p all set took it, p all clear and x17's p with p9 clear did not;
    // silicon's program p differs only in p9 and lands at 60156610 4014012a).  Only that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x01181848, 0x80012800 })) {
        state.r[3] = 0;
        if (state.p[9] != 0) state.pending_jmp_offset = 0x94;
        return;
    }
    // 1126: 00000016 54640000 4002e740 clears e6 and R7.  1388 (mk161): it also sets p1, from any
    // e6 (0x13CE, 0, 0x8000), R7 (0x3007, 0) and p (all set, all clear); no other p moves.  Only
    // that word.
    if (wordsEq(bundle, &.{ 0x00000016, 0x54640000, 0x4002E740 })) {
        // 1721 (kits 579, 582): p1 is R1 >= A10 (signed 16), kit 161's frame had it so.
        state.p[1] = @intFromBool(sx16(state.r[1]) >= sx16(state.readA(10)));
        state.e[6] = 0;
        state.r[7] = 0;
        return;
    }
    // 1088, 1090, 1102, 1105, 1107, 1108: head & 0xFFF07E1F == 0x8010200B is A<head[19:15]> <-
    // Y:[e<head[8:5]>] (16 bits, e and the other A kept).  Measured for A1..A15 through e1, e2, e3, e6, e7,
    // e9, e12.  1134: e13 too (one word loads A9 <- Y:[e13] = 0xE20D; why 1108 read something else is OPEN).
    // 1118: A16 through e1 (read back by stx A16); A18+ and A16 / A17 through another e stay refused.  1481:
    // 8018a02b, A17 through e1, is admitted on the 5-bit field 1118 showed (not measured on its own).
    if (bundle.len == 1 and head & 0xFFF07E1F == 0x8010200B) {
        const dest: u32 = (head >> 15) & 0x1F;
        const src: u32 = (head >> 5) & 0xF;
        const src_ok = switch (src) {
            1, 2, 3, 6, 7, 9, 12, 13 => true,
            else => false,
        };
        if (dest == 0 or dest > 17 or (dest >= 16 and src != 1) or !src_ok) return RunError.UnknownForm;
        state.setA(dest, (state.getY(state.e[src]) orelse 0) & 0xFFFF);
        return;
    }
    // 1101, 1104: 00000010 a0064240 decrements e2 and writes p1 <- (new e2 > 0, signed
    // 16): 1 -> 0 clears p1, 0 -> 0xFFFF clears it.  Only that word.
    if (bundle.len == 2 and head == 0x00000010 and bundle[1] == 0xA0064240) {
        state.e[2] = (state.e[2] -% 1) & 0xFFFF;
        state.p[1] = @intFromBool(sx16(state.e[2]) > 0);
        return;
    }
    // 1113: 00200018 40030030 00028055 00000000 counts e5 down, sets p3 <- (new e5 > 0,
    // signed 16) and s1 <- 0, the 1110 counter writing p3.  Only that word.
    if (bundle.len == 4 and head == 0x00200018 and bundle[1] == 0x40030030 and bundle[2] == 0x00028055 and bundle[3] == 0) {
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[3] = @intFromBool(sx16(state.e[5]) > 0);
        state.s[1] = 0;
        return;
    }
    // 1114: 80025416 01180019 80004000 jumps q + 32 after two delay bundles on p3 only (p1, p2, p5, p9, p14,
    // p15 inert), not unconditionally as 917's S1[8:5] = 0 reads.  The field holding 3 is not separated
    // (S1[22:19] fits it and 917's word).  1491 (sweep of 8014206b .. 9ca07fd3 20000a03, 80025416 01180019
    // ..): with p3 clear it writes e3 <- 0x12A0, its h[20:5], whatever e3, e0 and R4 held; nothing else
    // moved.  Taken, it is given the same write (INFERRED: a run's band count loads through e3 in the
    // second slot).  Only that word.
    if (bundle.len == 3 and head == 0x80025416 and bundle[1] == 0x01180019 and bundle[2] == 0x80004000) {
        if (state.p[3] != 0) {
            state.pending_jmp_offset = 32;
        }
        state.e[3] = (head >> 5) & 0xFFFF;
        return;
    }
    // 1074, 1107: c923016d writes p2 <- (s4 <= 0, signed 16) and nothing else; s6, the
    // e family and the other p do not feed it.  Only that word.
    if (bundle.len == 1 and head == 0xC923016D) {
        state.p[2] = @intFromBool(sx16(state.s[4]) <= 0);
        return;
    }
    // 1107, 1809: 3e240c74 db320d2c loads s8 <- Y:[e3] << 8 and sets e6 <- e3 + 1; fact 105's
    // 0xB600 was this load on other seeds.  1107 read the low 16 bits only; the top byte is the
    // twiddle's, without which packet 4's two middle samples are 0.  Only that word.
    if (bundle.len == 2 and head == 0x3E240C74 and bundle[1] == 0xDB320D2C) {
        state.s[8] = y8_1610(state, state.e[3]);
        state.e[6] = (state.e[3] +% 1) & 0xFFFF;
        return;
    }
    // 1336 (mk101, mk101b, mk102, mk103): 9c034359 00080595 52000110 0000002c (x19 classes
    // (0, 2, 0)) lets q + 4 .. q + 0x1B run once (a bundle starting there and running past
    // completes; one starting at q + 0x1C does not), then the core stalls: in kits for good
    // (stream fed or not, R8 / e8 / s8 0 or 3, an x02 at the end), while a longer program went on
    // past it.  What releases it is OPEN; x17 runs on, as that program did.  1340 (mk105-mk109): the
    // word itself writes s5 <- s5 + s9, p10 <- 1 and A<2 * S1[2:0] + h[31]> = A11 <- #h[20:5] =
    // 0x1A1A (the next bundle's X:[A11] load then read that cell), s9 left alone; with it in
    // front, a longer program's counted jump (1337) ran its full count.  Only that word.
    if (bundle.len == 4 and head == 0x9C034359 and bundle[1] == 0x00080595 and bundle[2] == 0x52000110 and bundle[3] == 0x0000002C) {
        state.s[5] = (state.s[5] +% state.s[9]) & M24;
        state.p[10] = 1;
        state.setA(11, (head >> 5) & 0xFFFF);
        return;
    }
    // 1801 (1072, ck167): 078081d5 c40aa800 is s1 <- |s1|, e5 <- e5 - 1, p2 <- (new e5 > 0), the scan
    // loop's count one ahead of its loads (silicon leaves with e5 = -1 after 0x400 of them).  1072
    // read it as an endless hardware loop: alone it never comes back (kit 614 too), which this does not
    // explain; run whole, the scan leaves every register as here (kit 614, 1 to 7 words).  Only that word.
    if (bundle.len == 2 and head == 0x078081D5 and bundle[1] == 0xC40AA800) {
        state.s[1] = @abs(sx24(state.s[1])) & M24;
        state.e[5] = (state.e[5] -% 1) & 0xFFFF;
        state.p[2] = @intFromBool(sx16(state.e[5]) > 0);
        return;
    }
    if (low5 == 0x10 and bundle.len >= 2) {
        // 1317 (mk83): 3034c0b0 4ca60008 writes R6 <- 0 and A1 <- 0 and leaves p2 / p3 (the ystm
        // path cleared them and loaded A1 from Y); that Y cell and the old A1 do not feed it.  A Y store beside it is unmeasured.  Only that word.
        // 1372: it also writes its address e<h[8:5]> = e5 <- y + i = R6 + 0x83 (fn h[20:17] = 10,
        // R6 read before its clear; silicon e5 0x13CB -> 0x144E), as 1360's ystm wrote y - i.
        if (head == 0x3034C0B0 and bundle[1] == 0x4CA60008) {
            state.e[5] = (state.r[6] +% 0x83) & 0xFFFF;
            state.r[6] = 0;
            state.setA(1, 0);
            return;
        }
        // 1060: 00400010 65660013, any p: e2 <- Y:[e2], s2 <- X:[A12].  Only that word.
        if (head == 0x00400010 and bundle[1] == 0x65660013) {
            const y: u32 = (state.getY(state.e[2]) orelse 0) & 0xFFFF;
            const x: u32 = (state.readX(state.readA(12)) orelse 0) & M24;
            state.e[2] = y;
            state.s[2] = x;
            return;
        }
        // 1061, 1106: 00144610 401401e0, any p: e3 <- R2 + 0x1E00 (1061's frames
        // seeded R2 = 0x3002, hence 0x4E02 there; e3 itself and R3 do not feed it).  Only that word.
        if (head == 0x00144610 and bundle[1] == 0x401401E0) {
            state.e[3] = (state.r[2] +% 0x1E00) & 0xFFFF;
            return;
        }
        // mk65: 42029050 / 42029030 / 42029070 with 60248100 / 60248080 / 60248180 load A<h[29:25]> =
        // A1 <- #h[20:5] (0x1482 / 0x1481 / 0x1483, whatever A1 held) and clear s<S2[8:7]> (s2 / s1 /
        // s3), nothing else.  Only those three words.
        if ((head == 0x42029050 and bundle[1] == 0x60248100) or (head == 0x42029030 and bundle[1] == 0x60248080) or
            (head == 0x42029070 and bundle[1] == 0x60248180))
        {
            state.setA((head >> 25) & 0x1F, (head >> 5) & 0xFFFF);
            state.s[(bundle[1] >> 7) & 3] = 0;
            return;
        }
        // 1272: two words measured whole, any p: 00200010 60848030 (a class-011 pair) leaves
        // s1 = 0 and e6 = 0; 00000010 a0062220 (class-101 agu10r) leaves e1 = old e1 - 1.
        if (head == 0x00200010 and bundle[1] == 0x60848030) {
            try execPair(gpa, state, bundle);
            state.s[1] = 0;
            state.e[6] = 0;
            return;
        }
        // 1320 (mk86): 00400010 a0076560 leaves e11 = old e11 - 1, as
        // 1272's sibling does e1.  Only that word.
        if (head == 0x00400010 and bundle[1] == 0xA0076560) {
            const e11: u32 = (state.e[11] -% 1) & 0xFFFF;
            try execAgu10r(gpa, state, bundle);
            state.e[11] = e11;
            return;
        }
        if (head == 0x00000010 and bundle[1] == 0xA0062220) {
            const e1: u32 = (state.e[1] -% 1) & 0xFFFF;
            try execAgu10r(gpa, state, bundle);
            state.e[1] = e1;
            return;
        }
        // 1396 (mk173): 80000010 30f87c05 (h[31] set, a class-001 second with S[14] = 1, which ldi2 refuses)
        // jumps to q + 4 * sext14(S[13:0]) + 2 = q - 0xFEA after two slots, with x17's p at 80000010 30f87c05
        // (p_prog only; kit 172 had it miss every other pad too). 966's rule without the + 2; whether the + 2
        // holds for 966's words is OPEN.  Any other effect is OPEN.  Only that word.  1505 (mk357): it also
        // stores s7 to Y:[e8], any p, e8 unmoved (Y:0x904 <- 0x723, the s7 seed): the packet-0 Y:0x13BA <- 1.
        if (head == 0x80000010 and bundle[1] == 0x30F87C05) {
            state.pending_jmp_offset = (@as(i32, @bitCast(bundle[1] << 18)) >> 18) * 4 + 2;
            state.putY(gpa, state.e[8], state.s[7] & 0xFFFF) catch return RunError.OutOfMemory;
            return;
        }
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b101) return execAgu10r(gpa, state, bundle);
        if (s_class == 0b001) return execLdi2(gpa, state, bundle);
        if (s_class == 0b011) {
            const s7: u32 = (bundle[1] >> 7) & 1;
            if (s7 == 1) return execXld10(gpa, state, bundle);
            return execPair(gpa, state, bundle);
        }
        if (s_class == 0b111) return execYld10(gpa, state, bundle);
        if (s_class == 0b110) return execEalu(gpa, state, bundle);
        if (s_class == 0b000) return execBcc(gpa, state, bundle);
        if (s_class == 0b100) return execX10Alu(state, bundle);
        if (s_class == 0b010) return execYstm(gpa, state, bundle);
    }
    if (low5 == 0x14 and bundle.len >= 2 and (bundle[1] >> 25) & 1 == 1) {
        // ypair class 110 admits head[31:29] 0-3 (616); head[31] = 1 leaves the s write undone
        // and the rest is unmeasured: refused.  Class 111 and yagu keep head[31:29] 0 / 2.
        if (bundle[1] >> 29 == 0b110) {
            if (head >> 31 == 1) return RunError.UnknownForm;
            return execYpair(state, bundle);
        }
        // 891: head class 010 with a class-000 second and S[28:25] = 5 is its own A / s form;
        // ytst keeps the rest.
        if (head >> 29 == 0b010 and bundle[1] >> 29 == 0 and (bundle[1] >> 25) & 0xF == 5) return execX14A(gpa, state, bundle);
        if (head & 0xA0000000 == 0) {
            if (bundle[1] >> 29 == 0b100) return execYagu(state, bundle);
            if (bundle[1] >> 30 == 0b11) return execYpair(state, bundle);
        }
    }
    // 1077: 9ca00012 a0000003 changes no register in any frame; the x12 AGU rule wrote
    // A6 <- 0 for it.  Only that word.
    if (bundle.len == 2 and head == 0x9CA00012 and bundle[1] == 0xA0000003) return;
    // 1081: 9c406012 a0000003 A7 <- A7 + R3 (16 bits), not the x12 AGU rule's A6 <- 0.
    // Only that word.
    if (bundle.len == 2 and head == 0x9C406012 and bundle[1] == 0xA0000003) {
        state.setA(7, (state.a[7] +% state.r[3]) & 0xFFFF);
        return;
    }
    // 1082, 1087: 0680000e 20156200 s2 <- s2 >> 1 (arithmetic: 0x8000 gives 0xC000
    // in the 16 bits read back), s4 <- 0.  Only that word.
    if (bundle.len == 2 and head == 0x0680000E and bundle[1] == 0x20156200) {
        const v: u32 = @as(u32, @bitCast(sx24(state.s[2]) >> 1)) & M24;
        state.s[2] = v;
        state.s[4] = 0;
        return;
    }
    // 1368: 2bc00012 72080000 (a class-011 second, whose x12 AGU slots all name index 0) runs as
    // tst: it cleared p<S[28:25]> = p9 under cond 30 with A<head[29:26]> = A10 = 0 in a longer
    // program.  618's 2bc000b2 72080001 (same shape) is an AGU: only that word.
    if (bundle.len == 2 and head == 0x2BC00012 and bundle[1] == 0x72080000) return execTst(state, bundle);
    if (low5 == 0x12 and bundle.len == 2 and bundle[1] & 0xE1F00000 == 0x20000000 and (bundle[1] >> 19) & 1 == 1) {
        return execTst(state, bundle);
    }
    if (low5 == 0x0A and (head >> 30) & 1 == 1 and (head >> 20) & 3 == 3) return execPar(gpa, state, head);
    // 889: class-0A words with [30] = 1 and ldy's enable [9] clear read z ([30] = 0 wedges).
    if (low5 == 0x0A and bundle.len == 1 and (head >> 30) & 1 == 1 and (head >> 9) & 1 == 0) return execZmv(state, head);
    if (low5 == 0x14 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b001) return execXst(gpa, state, bundle);
        if (s_class == 0b000) return execYtst(gpa, state, bundle);
        if (s_class == 0b101) return execYrm(gpa, state, bundle);
        if (s_class == 0b010) return execPc14(gpa, state, bundle);
        // 1251: 26a08694 9203a100 (class-100 second) writes s<h[24:21]> = s5 <- R<S[16:13]> = R13,
        // 16 bits, zero-extended; nothing else.  Only that word.
        if (head == 0x26A08694 and bundle[1] == 0x9203A100) {
            state.s[5] = state.r[13] & 0xFFFF;
            return;
        }
        // 486: a class-011 second with S[28:27] = 10 writes the immediate unconditionally.
        if (s_class == 0b011 and (bundle[1] >> 27) & 3 == 2 and pc14C3PMeasured(bundle)) return execPc14(gpa, state, bundle);
    }
    if (low5 == 0x12 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        // S class 011 runs as 001 (618).
        if (s_class == 0b001 or s_class == 0b011) {
            // 1521: with S[19] set the bundle is also a tst: p<S[28:25]> <- cond h[25:21] of A<h[29:26]> -
            // S[5:3], A read before the AGU writes (census and kits: 0bcd20b2 23b80068 p1, 0bc000d2 2af80388
            // / 0bc00192 2af80388 / 0bcd20b2 2bb80388 p5, 0bcdb552 36180068 p11, 27c401f2 p1 set under cond
            // 30; 2be00132 24980000 p2, 236c8672 p3, 23a00032 p1 clear under conds 31, 27, 29).
            const tst_p: u32 = if ((bundle[1] >> 19) & 1 == 1) (bundle[1] >> 25) & 0xF else 0;
            const cond = tst_p != 0 and tstCondOf(state, bundle);
            // 1538, 1728: S[20:19] = 10 is a tst too, against R<h[16:13]> in the constant's place, read
            // before the AGU writes.  2ba021f2 24900000 sets p2 = A10 <= R1 (1 in both seed frames, 0 on the
            // first of two sections); 1fa4f332 28100000 p4 = A7 <= R7 (kit 389: 1 for A7 = 0, 1, 5 and 0x8000
            // beside R7 = 0x3007).
            const set_p: u32 = if ((bundle[1] >> 19) & 3 == 2) (bundle[1] >> 25) & 0xF else 0;
            const cond_r = set_p != 0 and tstCond(@intCast((head >> 21) & 0x1F), @truncate(state.readA((head >> 26) & 0xF) -% state.r[(head >> 13) & 0xF]));
            try execX12Agu(gpa, state, bundle);
            if (tst_p != 0) state.p[tst_p] = @intFromBool(cond);
            if (set_p != 0) state.p[set_p] = @intFromBool(cond_r);
            return;
        }
        // S class 111 runs as 101 (fact 551).
        if (s_class == 0b101 or s_class == 0b111) return execX12Aset(gpa, state, bundle);
    }
    if (low5 == 0x0B) {
        const high3: u32 = (head >> 29) & 0x7;
        if (high3 == 0b010 or high3 == 0b011) return execJmp(gpa, state, head);
        if (high3 == 0b001 and (head >> 19) & 1 == 1) return execPlog(gpa, state, head);
        if (high3 == 0b100 or high3 == 0b101) return execAset0b(state, head);
    }
    // jr2 (302, 303, 617): 0x11 + a class-100 second with w1[23:21] = 001.
    // 1386 (mk160): c0903c51 20200003 stores Y:[e1] <- s3 and moves no register.  Only that word.
    if (bundle.len == 2 and head == 0xC0903C51 and bundle[1] == 0x20200003) {
        state.putY(gpa, state.e[1], state.s[3] & 0xFFFF) catch return RunError.OutOfMemory;
        return;
    }
    if (low5 == 0x11 and bundle.len == 2 and bundle[1] >> 29 == 0b100 and (bundle[1] >> 21) & 7 == 1) return execJr2(gpa, state, bundle);
    // The class-05 ALU word with its [25:19] modifiers (fact 65-67).
    if (low5 == 0x05 and (head >> 30) == 1) return execAlu(gpa, state, head);
    // ptst at class 011: head[29] is the dest's bit 3 (fact 219).
    if (low5 == 0x0D and (head >> 29) == 0b011) return execPtst(gpa, state, head);
    // lde with [31] = 1 (fact 280): same fields as class 01x.
    if (low5 == 0x06 and (head >> 30) == 0b11) return execLde(gpa, state, head);
    // lde class 101 (fact 479): e<h[29:26]> <- #h[20:5]; h[29] = 1 makes it e8..e15.
    // The halt-deadline arm is the runner's.
    if (low5 == 0x06 and (head >> 29) == 0b101) return execLde(gpa, state, head);
    // rop at classes 011 and 100 (fact 281, 285): s<[29:26]>. 1581 (kit 437): class 110 is rop too: cc2c2107
    // s3 <- e8 + R1 through AGU10 fn 6 (0x4081 / 0x1A11 under two seed sets).
    if (low5 == 0x07 and ((head >> 29) == 0b011 or (head >> 29) == 0b100 or (head >> 29) == 0b110)) return execRop(gpa, state, head);
    if (low5 == 0x0C and (head >> 31) == 1) return execRagu0c(state, head);
    if (low5 == 0x0F and bundle.len == 2) {
        const w1 = bundle[1];
        if (w1 >> 29 == 0b001 and (head >> 29) != 0b001) return execSte(gpa, state, bundle);
        if (w1 >> 29 == 0b101 and w1 & 0x00500000 == 0x00500000) return execStx0f(gpa, state, bundle);
        if (w1 >> 29 == 0b101) return execRimm(state, bundle);
        // 757: st.y with a class-011 second; the loop head (0x6044800x) keeps its own row.
        if (w1 >> 29 == 0b011 and head >> 29 != 0b001 and head & 0xFFFFFFF0 != 0x60448000) return execSte011(state, bundle);
    }
    if (low5 == 0x08 and (head >> 29) == 0b010 and (head >> 5) & 0x30 == 0x30) {
        return execStk(gpa, state, head);
    }
    // 1244: class 010 with op [10:5] = 0x11 or 0x13 (stk's class, not its 0x30 + k) changed no
    // s, e, R or A, no Y at e1 / e3, cleared no p and did not jump (s field 0 and 5).
    if (low5 == 0x08 and (head >> 29) == 0b010 and ((head >> 5) & 0x3F == 0x11 or (head >> 5) & 0x3F == 0x13)) return;
    // Every measured br has h[31:30] = 00; c0400668 (h[31:30] = 11) read as one jumped
    // +0x800 into the wrong path, so other classes are refused until measured.
    if (low5 == 0x08) {
        if (head >> 30 != 0) return RunError.UnknownForm;
        return execBr(gpa, state, head);
    }
    // 1116: 9c05d7f5 300003e0, the x15Pt form under lut 3 with S[7] = 1: p8 <- NOT p12
    // (p<S[6:3]>; the other source is p0), whatever p8 held; no other p moves.  The e1 <-
    // #h[20:5] write is 860's.  Only that word.
    if (bundle.len == 2 and head == 0x9C05D7F5 and bundle[1] == 0x300003E0) {
        state.e[1] = (head >> 5) & 0xFFFF;
        state.p[8] = 1 - state.p[12];
        return;
    }
    if (low5 == 0x15 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        if (s_class == 0b101) return execX15Alu(gpa, state, bundle);
        if (s_class == 0b001) return execX15Pt(gpa, state, bundle);
    }
    if (low5 == 0x16 and bundle.len >= 3) {
        // 1315 (mk80, mk81): 003801d6 18a82040 a042a100 writes p1 <- !p2 and nothing else visible (two seed sets; p all 1 / all 0; each p cleared alone).  Which
        // fields name p1 and p2 is OPEN.  Only that word.
        // 1390 (mk163): it also writes e2 <- e2 + R10 and R5 <- the same sum (16 bits; 0x1020 +
        // 0x5A31), in any p; no other e or R moves.
        if (head == 0x003801D6 and bundle[1] == 0x18A82040 and bundle[2] == 0xA042A100) {
            const sum: u32 = (state.e[2] +% state.r[10]) & 0xFFFF;
            state.e[2] = sum;
            state.r[5] = sum;
            state.p[1] = @intFromBool(state.p[2] == 0);
            return;
        }
        // 1041: 44029536 00040052 e1a70019 writes A<2 * S1[2:0] + h[31]> = A4 <-
        // #h[20:5] = 0x14A9 and nothing else, in any p.  Only that word is admitted.
        if (head == 0x44029536 and bundle[1] == 0x00040052 and bundle[2] == 0xE1A70019) {
            state.setA(4, (head >> 5) & 0xFFFF);
            return;
        }
        const s2_class: u32 = (bundle[2] >> 29) & 0x7;
        const s2_mode: u32 = (bundle[2] >> 16) & 0x1F;
        const s1_class16: u32 = (bundle[1] >> 29) & 0x7;
        // mk42, mk44: 80025036 01300000 80000000 (S1[20] set) is no call: kits never reached its
        // call target, and a longer program on silicon ran on (923's measured call has S1[20] = 0).  The
        // longer-program readings come from halt probes that can catch a later arrival, so this is
        // provisional.  Only that word.
        if (head == 0x80025036 and bundle[1] == 0x01300000 and bundle[2] == 0x80000000) return;
        if ((bundle[1] >> 21) & 7 == 1 and bundle[2] >> 31 == 1 and (bundle[2] >> 29) & 1 == 0) return x16Call(state, bundle);
        if (s2_class == 0b110 and s1_class16 == 0 and s2_mode <= 7) return execX16Mul(gpa, state, bundle);
        if (s2_class == 0b110 and s1_class16 == 1) return execX16Mac(state, bundle);
        if (s2_class == 0b100) return execX16Agu100(state, bundle);
        if (bundle[1] & 0xFF00FFFF == 0 and bundle[2] & 0xFFF7FFF0 == 0xE0370000) return x16YSave(gpa, state, bundle);
        // 1276: 0002f1b6 40140000 e0376101 (S1[30] set) is the same save: Y:[e1] <- s1, then
        // e1 <- #h[20:5] = 0x178D, under two seed sets.  Only that word.
        if (head == 0x0002F1B6 and bundle[1] == 0x40140000 and bundle[2] == 0xE0376101) return x16YSave(gpa, state, bundle);
        // 783: head[31] with head[30:25] 0x20-0x22, S1 class 000 with S1[18]: the stream read.
        const code16: u32 = (head >> 25) & 0x3F;
        if (s2_class == 0b111 and s1_class16 == 0 and code16 >= 0x20 and code16 <= 0x22 and (bundle[1] >> 18) & 1 == 1 and (head >> 31 == 1 or (head == 0x40000016 and bundle[1] & ~@as(u32, 0xF) == 0x00040000))) return execStreamRead(state, bundle);
        // 778: S1[18] with S2 & 0xE0050000 = 0xE0040000 is b16 under S1 classes other than
        // 000; class 000 keeps x16alu (563, 571 measured bundles match the same pattern).
        if (s2_class == 0b111 and s1_class16 != 0 and ((bundle[1] >> 18) & 1 == 1 and bundle[2] & 0xE0050000 == 0xE0040000)) return execX16B16(gpa, state, bundle);
        if (s1_class16 == 1 and s2_class == 0b111) return execX16B16(gpa, state, bundle);
        // 1039, 1073, 1076: x16 with S1 = 01005000 and p1 = 0 loads s<head[25:21]> <- X:[A<S2[8:4]>]
        // (A kept): s1 / A3, s8 / A13, s3 / A1.  1767: p1 = 1 jumps to q + sx15(S2[23:9]) (-13, -2,
        // -2) after two delay bundles, the load running too, and the load is 24 bits: INFERRED (the
        // frames saw the jump leave, and read 16 bits).  Only those three words.
        if (bundle[1] == 0x01005000 and ((bundle[0] == 0x00200016 and bundle[2] == 0x01FFE638) or
            (bundle[0] == 0x01000016 and bundle[2] == 0x01FFFCD8) or
            (bundle[0] == 0x00600016 and bundle[2] == 0x01FFFC18)))
        {
            const v: u32 = (state.readX(state.readA((bundle[2] >> 4) & 0x1F)) orelse 0) & M24;
            const d: u32 = (bundle[0] >> 21) & 0x1F;
            if (state.p[1] != 0) state.pending_jmp_offset = @as(i32, @bitCast((bundle[2] >> 9) << 17)) >> 17;
            if (d != 0 and d < 16) state.s[d] = v;
            return;
        }
        // 1065, 1084: 00000396 93100008 6609e012: s2 <- e5, s3 <- s3 ^ 1, and on p1 = 1 a
        // jump to q + 0x27 after the two delay bundles (sled: p1 = 0 lands W + 5, p1 = 1 W + 0x27).
        // Whether the writes also run when taken is unmeasured (the taken dump skips s1..s7).
        // Only that word.
        if (bundle[0] == 0x00000396 and bundle[1] == 0x93100008 and bundle[2] == 0x6609E012) {
            const e5: u32 = state.e[5];
            state.s[3] ^= 1;
            state.s[2] = e5;
            if (state.p[1] != 0) state.pending_jmp_offset = 0x27;
            return;
        }
        if (s1_class16 == 0 and s2_class == 0 and (head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF != 0) return x16Jump(state, bundle);
        // 1573: the offset-0 form with an X load into s<head[24:21]> (a 3-bundle loop with its
        // two delay slots).
        if (s1_class16 == 0 and s2_class == 0 and (head >> 25) & 3 != 3 and (bundle[2] >> 9) & 0x7FFF == 0 and (head >> 21) & 0xF != 0 and bundle[1] & 0xFFFFFF == 0x005000 and bundle[2] & 0xFFFFFF0F == 8) return x16Jump(state, bundle);
        if (s1_class16 == 0 and s2_class == 0 and (bundle[2] >> 12) & 1 == 1) return execX16Sh(state, bundle);
        if (bundle[0] == 0x00200016 and bundle[1] == 0x42046001 and bundle[2] == 0x40000080) return execX16XsA(state, bundle);
        if (s2_class == 0b010 and (s1_class16 == 0 or (bundle[1] >> 24) & 1 == 1)) return execX16Xs(state, bundle);
        if (s1_class16 == 3 and s2_class == 0b000) return execX16Xld(state, bundle);
        if (s1_class16 == 3 and s2_class == 0b111) return execX16St2(gpa, state, bundle);
        // 1250: S1 class 100 (S1[27:0] = 0x0040000 only) is st2 too: Y:[e1] <- s13, X:[A13] <- s9.
        if (s1_class16 == 4 and bundle[1] & 0x0FFFFFFF == 0x00040000 and s2_class == 0b111) return execX16St2(gpa, state, bundle);
        if (s2_class == 0b101) {
            if (s1_class16 == 0) return execX16Agu2(state, bundle);
            return execX16AguMul(state, bundle);
        }
        // 879: head code 0x0E with S1 mux 110 is its own shape (s / e / A slots).
        if (s1_class16 == 0 and s2_class == 0b111 and code16 == 0x0E and (bundle[1] >> 12) & 7 == 6) return execX16Esa(state, bundle);
        if (s1_class16 == 0 and s2_class == 0b111) return execX16AluX(gpa, state, bundle);
        if (s1_class16 == 0 and s2_class == 0b000) return execX16Ld(state, bundle);
        if (s2_class == 0b011) return execX16Agu(gpa, state, bundle);
        if (s2_class == 0b001) {
            // head[25:11] carrying an ALU05 payload → x16.hd (head-ALU).
            const alu_code: u32 = (head >> 5) & 0x3F;
            const alu_dest: u32 = (head >> 15) & 0xF;
            if (alu_dest != 0 and alu_code != 0) return execX16Hd(gpa, state, bundle);
            return execX16Mul2(gpa, state, bundle);
        }
    }
    if (low5 == 0x13 and bundle.len >= 2) {
        const s_class: u32 = (bundle[1] >> 29) & 0x7;
        // S class 011 runs as 001 (621).
        if (s_class == 0b001 or s_class == 0b011) return execX13Agu(gpa, state, bundle);
        if (s_class == 0b101) {
            const h13 = bundle[0];
            const code13: u32 = (h13 >> 5) & 0x3F;
            if ((bundle[1] >> 19) & 1 == 1) return execMul13(gpa, state, bundle);
            if (code13 != 0) return execX13St(gpa, state, bundle);
            // mul13 dest field location still open; not yet modelled.
            return RunError.UnknownForm;
        }
    }
    if (low5 == 0x18 and bundle.len >= 4) {
        // 1066: 80a00018 01430001 00028000 0c528000, any p: s5 <- 0, e5 <- e6, A3 <- A5.
        // Only that word.
        if (head == 0x80A00018 and bundle[1] == 0x01430001 and bundle[2] == 0x00028000 and bundle[3] == 0x0C528000) {
            const e6: u32 = state.e[6];
            const a5: u32 = state.readA(5);
            state.s[5] = 0;
            state.e[5] = e6;
            state.setA(3, a5);
            return;
        }
        // 1802 (kit 601): 08200018 80005790 .., 1075's of the scaled pass: s9 <- s12:s11 + 2 * s1 * s4, s7 <-
        // (s7 + s9) / 4.
        if (wordsEq(bundle, &.{ 0x08200018, 0x80005790, 0x00501229, 0xC4742C39 })) {
            const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[4]));
            state.s[7] = quarter1802(sx24(state.s[7]) + sx24(state.s[9]));
            state.s[9] = acc;
            state.s[1] = (state.readX(state.readA(8)) orelse 0) & M24;
            return;
        }
        // 1075: 1e200018 80005aa0 00500e2b c0742c39, any p: s7 <- s12:s11 + 2 * s1 * s5 (1752), s10 <- s7 + s10 (1750),
        // s1 <- X:[A8] (A8 kept), operands read first.  Only that word.
        if (head == 0x1E200018 and bundle[1] == 0x80005AA0 and bundle[2] == 0x00500E2B and bundle[3] == 0xC0742C39) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const acc: u32 = hi1748(pair1748(state, 12, 11) + mul1748(state.s[1], state.s[5]));
            const sum: u32 = add1613(state.s[7], state.s[10]);
            state.s[7] = acc;
            state.s[10] = sum;
            state.s[1] = x;
            return;
        }
        // 1059: 0e000018 6804e800 00040001 81044118, any p: s2 <- s6:s1 + 2 * s2 * s8 (1758),
        // s8 <- s4 >> s3 (1757).  Only that word.
        if (head == 0x0E000018 and bundle[1] == 0x6804E800 and bundle[2] == 0x00040001 and bundle[3] == 0x81044118) {
            state.s[2] = hi1748(pair1748(state, 6, 1) + mul1748(state.s[2], state.s[8]));
            state.s[8] = shift1757(state.s[4], state.s[3]);
            return;
        }
        // 1688 (kit 560): 00600038 80030040 00028048 00000000: s3 <- #1 (head), e2 <- e2 - 1, p4 <- (new e2 >
        // 0, signed 16).  Only that word.
        if (wordsEq(bundle, &.{ 0x00600038, 0x80030040, 0x00028048, 0x00000000 })) {
            state.s[3] = 1;
            state.e[2] = (state.e[2] -% 1) & 0xFFFF;
            state.p[4] = @intFromBool(sx16(state.e[2]) > 0);
            return;
        }
        // 1054: 8e000018 42250831 28110635 ec0781d2, any p: s2 <- s4:s5 + 2 * s2 * s8 (1759), s8 <- s1 >> s3 (1757),
        // e2 <- e6 + 1, e6 <- e3 - 1, A3 <- A15 + 1, operands read first.  Only that word.
        if (head == 0x8E000018 and bundle[1] == 0x42250831 and bundle[2] == 0x28110635 and bundle[3] == 0xEC0781D2) {
            const s2: u32 = hi1748(pair1748(state, 4, 5) + mul1748(state.s[2], state.s[8]));
            const e2: u32 = (state.e[6] +% 1) & 0xFFFF;
            const e6: u32 = (state.e[3] -% 1) & 0xFFFF;
            const a3: u32 = (state.readA(15) +% 1) & 0xFFFF;
            state.s[2] = s2;
            state.s[8] = shift1757(state.s[1], state.s[3]);
            state.e[2] = e2;
            state.e[6] = e6;
            state.setA(3, a3);
            return;
        }
        // 1040: 80800018 80028024 0000a97b 00048100 loads s4 <- X:[A9 + e14] (old
        // values), A9 <- A9 + e14 + 1, e14 <- 0xFFFF and p2 <- 0; no p gate.  Only that word.
        if (head == 0x80800018 and bundle[1] == 0x80028024 and bundle[2] == 0x0000A97B and bundle[3] == 0x00048100) {
            const addr: u32 = (state.readA(9) +% state.e[14]) & 0xFFFF;
            state.s[4] = (state.readX(addr) orelse 0) & M24;
            state.setA(9, (addr +% 1) & 0xFFFF);
            state.e[14] = 0xFFFF;
            state.p[2] = 0;
            return;
        }
        const w3_class: u32 = (bundle[3] >> 29) & 0x7;
        const w1_mode: u32 = (bundle[1] >> 12) & 0x7;
        // Class 110's X store (599) is measured beside the p / multiply slots only.
        const st110 = w3_class == 0b110 and (bundle[2] >> 22) & 3 == 3;
        if (st110 and (((bundle[3] >> 8) & 1) == 1 or w1_mode == 5)) return RunError.UnknownForm;
        if (w3_class == 0b110 and ((bundle[3] >> 8) & 1) == 1) {
            // The class-110 p write and multiply slots run beside the branch (fact 470: own-x18p1 carries
            // w3[8] with branch predicate p0). 1684 (kit 558): the branch reads its p before that write
            // (00000018 002c0000 30006000 c0000100, p3 for both: clear runs on and ends 1, set jumps).
            try execX18Br(gpa, state, bundle);
            try x18PWrite(state, bundle);
            return execX18Mpy(gpa, state, bundle);
        }
        if (w3_class == 0b011 and bundle[3] & 0x101 == 0x100) return execX18Br(gpa, state, bundle);
        if (w3_class == 0b110) {
            // The ALU2 slot reads before the bundle writes, and writes last (527).
            const alu2 = try x18Alu110(state, bundle);
            const st_s: u32 = ((bundle[2] & 1) << 3) | (bundle[1] >> 29);
            const st_old: u32 = state.s[st_s];
            if (w1_mode == 5) {
                // The p write runs beside the X read too (706's word has w1 mode 5).
                try x18PWrite(state, bundle);
                // The multiply beside the X read reads xd before the read sets it (689).
                if ((bundle[2] >> 9) & 0xF != 0 or (bundle[2] >> 24) & 0xF != 0) try execX18Mpy(gpa, state, bundle);
                try execX18Xrd(gpa, state, bundle);
            } else if (bundle[2] != 0) {
                try x18PWrite(state, bundle);
                try execX18Mpy(gpa, state, bundle);
            } else try execX18Imm(gpa, state, bundle);
            if (alu2) |w| state.s[w.dest] = w.value;
            if (st110) {
                // X:[A<w2[21:17]>] <- sx24 s<{w2[0], w1[31:29]}> (599); the old s, and only
                // measured where nothing else in the bundle writes that s.
                if (state.s[st_s] != st_old) return RunError.UnknownForm;
                state.putX(gpa, state.readA((bundle[2] >> 17) & 0x1F), st_old & M24) catch return RunError.OutOfMemory;
            }
            // 345: A<2*w1[3:0] + head[31]> <- #head[20:5]; A31 is not a plain register (649).
            const a110: u32 = 2 * (bundle[1] & 0xF) + (bundle[0] >> 31);
            if (a110 == 31) return RunError.UnknownForm;
            if (a110 != 0) state.setA(a110, (bundle[0] >> 5) & 0xFFFF);
            return;
        }
        // 485, 487: with w2[17], w2[18] and w3[7] all clear a class-000 bundle may stop two
        // slots later or run on (own-x18e2nd-w17 of 180 runs, the template wedges with w3[8]
        // set or clear); no field decides yet.
        if (w3_class == 0b000 and bundle[2] & 0x60000 == 0 and bundle[3] & 0x80 == 0) return RunError.UnknownForm;
        if (w3_class == 0b000) return execX18C0(gpa, state, bundle);
        if (w3_class == 0b100) return execX18C4(gpa, state, bundle);
        if (w3_class == 0b011) return execX18C3(gpa, state, bundle);
        if (w3_class == 0b111) return execX18C7(gpa, state, bundle);
        if (w3_class == 0b101) return execX18C5(gpa, state, bundle);
        if (w3_class == 0b010) return execX18C2(gpa, state, bundle);
        if (w3_class == 0b001) return execX18C1(gpa, state, bundle);
    }
    if (low5 == 0x02 and bundle.len >= 6) {
        // The X store and the immediate/yd R source (fact 513) latch before the mode's
        // slots write and land after them.
        const y_side: u32 = x02YSide(state, bundle) & 0xFFFF;
        const common = try x02Common(state, bundle);
        const handled = try execX02Mode(gpa, state, bundle);
        try common.apply(gpa, state);
        // 1527 (census t1): mode 6 with w5[18] also runs the A slot's yd write, A<w2[21:17]> <- the fresh Y
        // word (00001802 00000000 ..: A1 = R2's word).  Mode 6's A slot otherwise is OPEN. 1541 (kit 389):
        // mode 1 too (00000162 00000000 ..: A2 = s2 = Y:[e7], two seeds, two patterns), with the fresh read
        // w5[12] only: 00000002 00000310 ..'s mode-1 00000002 00000310 00040000 10080000 00000808 c1040800
        // (w5[12] = 0) leaves A2 alone (ck22 at 40229a07).
        const mode: u32 = (bundle[4] >> 11) & 7;
        if ((mode == 6 or mode == 1) and (bundle[5] >> 18) & 1 == 1 and (bundle[5] >> 12) & 1 == 1 and (bundle[2] >> 17) & 0x1F != 0)
            state.setA((bundle[2] >> 17) & 0x1F, y_side);
        // 1314 (mk79): 00a75c02 20000110 00000000 03000000 40021028 e0020604 also loads
        // e2 <- #head[26:11], whatever e2 and s5 held (two seed sets).  Which
        // field names e2 is OPEN.  Only that word.
        if (head == 0x00A75C02 and bundle[1] == 0x20000110 and bundle[2] == 0 and bundle[3] == 0x03000000 and
            bundle[4] == 0x40021028 and bundle[5] == 0xE0020604) state.e[2] = (head >> 11) & 0xFFFF;
        // 1318: 01764c02 00000118 00002000 01800000 00001028 e0020000 also sets p1 <- 1 whatever R2 / R12 hold (four rows from p all 0); s5 <- e3 is x17's own.
        // Only that word.
        if (head == 0x01764C02 and bundle[1] == 0x00000118 and bundle[2] == 0x00002000 and bundle[3] == 0x01800000 and
            bundle[4] == 0x00001028 and bundle[5] == 0xE0020000) state.p[1] = 1;
        if (handled) return;
    }
    // 1056: 00000002 40000110 03060000 100309a3 000a1808 00001e00, any p:
    // s1 <- Y:[e2] << 8 and e2 += 1, A3 += 1, A2 <- A13 + rev(the new A3) (1758).  Only that word.
    if (bundle.len >= 6 and head == 0x00000002 and bundle[1] == 0x40000110 and bundle[2] == 0x03060000 and bundle[3] == 0x100309A3 and bundle[4] == 0x000A1808 and bundle[5] == 0x00001E00) {
        const e2: u32 = state.e[2];
        const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
        state.s[1] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.setA(2, (rev1758(a3, state.r[6]) +% state.a[13]) & 0xFFFF);
        state.setA(3, a3);
        return;
    }
    // 1055: 000000e2 00000110 04402001 13033da3 88d85843 00001e80, any p:
    // s8 <- Y:[e2] << 8 and e2 += 1, s2 <- s2 >> s3 (1757), e6 <- e6 - 1, A15 <- A13 + rev(A3)
    // (1758: kits 598, 601: A3's low R6 bits reversed, the rest kept), operands
    // read first; p1 <- (new e6 > 0, signed 16 bits) (1063).  Only that word.
    if (bundle.len >= 6 and head == 0x000000E2 and bundle[1] == 0x00000110 and bundle[2] == 0x04402001 and bundle[3] == 0x13033DA3 and bundle[4] == 0x88D85843 and bundle[5] == 0x00001E80) {
        const e2: u32 = state.e[2];
        const a15: u32 = (rev1758(state.readA(3), state.r[6]) +% state.readA(13)) & 0xFFFF;
        state.s[8] = y8_1610(state, e2);
        state.e[2] = (e2 +% 1) & 0xFFFF;
        state.s[2] = shift1757(state.s[2], state.s[3]);
        const e6: u32 = (state.e[6] -% 1) & 0xFFFF;
        state.e[6] = e6;
        state.setA(15, a15);
        state.p[1] = @intFromBool(sx16(e6) > 0);
        return;
    }
    // 1058: c0000003 00002003 01400a42 0000300c 00042a38 00040102, any p:
    // s5:s4 <- 2 * s1 * s2 (1758), s7 <- X:[A15] (A15 kept), A12 += 2, operands
    // read first.  Only that word.
    if (bundle.len >= 6 and head == 0xC0000003 and bundle[1] == 0x00002003 and bundle[2] == 0x01400A42 and bundle[3] == 0x0000300C and bundle[4] == 0x00042A38 and bundle[5] == 0x00040102) {
        const x: u32 = (state.readX(state.readA(15)) orelse 0) & M24;
        put1748(state, 5, 4, mul1748(state.s[1], state.s[2]));
        state.s[7] = x;
        state.setA(12, (state.a[12] +% 2) & 0xFFFF);
        return;
    }
    // 1053: 00000003 2000f300 01580270 10001401 00020818 20900d00, any p: s1 <- 2 * s3 * s8 - s1:s6 (1759),
    // s3 <- e2 + R2, A12 <- A1, A5 <- A1 + 1, operands read first.  Only that word.
    if (bundle.len >= 6 and head == 0x00000003 and bundle[1] == 0x2000F300 and bundle[2] == 0x01580270 and bundle[3] == 0x10001401 and bundle[4] == 0x00020818 and bundle[5] == 0x20900D00) {
        const s1: u32 = hi1748(mul1748(state.s[3], state.s[8]) - pair1748(state, 1, 6));
        const s3: u32 = (state.e[2] +% state.r[2]) & M24;
        const a1: u32 = state.readA(1);
        state.s[1] = s1;
        state.s[3] = s3;
        state.setA(12, a1);
        state.setA(5, (a1 +% 1) & 0xFFFF);
        return;
    }
    // 1124 (1120): this word jumps to q - 0xE8A after two delay bundles in every clean frame;
    // what condition, if any, it tests is OPEN (1120's blocked runs had carried-over state).
    if (wordsEq(bundle, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 })) {
        state.pending_jmp_offset = -0xE8A;
        return;
    }
    // 1119, 1124: this word writes e1 and clears p6 (from any p row and s1..s14), and nothing
    // else.  1492: e1 <- e4 - 1, 1119's 0x103F being the e4 seed 0x1040 less one (zero seeds give
    // 0xFFFF; silicon's 80000019 60004200 .. with e4 2 gave e1 1).
    if (wordsEq(bundle, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 })) {
        state.e[1] = (state.e[4] -% 1) & 0xFFFF;
        state.p[6] = 0;
        return;
    }
    // 1127, 1129: this word jumps to q + 0x123B (w1[30:18], relative: W 0x2000 and 0x2100 both)
    // and loads e6, nothing else moving.  1321: e6 <- R2 + 0x1451 (1127's 0x4453 was the R2
    // seed 0x3002 + 0x1451; R2 = 0, 7 and 0x10 give 0x1451, 0x1458, 0x1461).  Its
    // delay slots are unmeasured: fact 94's two.  Only that word.
    if (wordsEq(bundle, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 })) {
        // 1721 (ck146, kit 582): it jumps when R2 >= A10 only (signed 16), the group loop's end.
        if (sx16(state.r[2]) >= sx16(state.readA(10))) state.pending_jmp_offset = 0x123B;
        state.e[6] = (state.r[2] +% 0x1451) & 0xFFFF;
        return;
    }
    // 1110, 1111: this word jumps to q - 10 on p7 (the x03 layout) and sets e9 <- e2 + R6,
    // A6 += 1, s2 <- 0, operands read first.  Its s1 write is OPEN (kept).  Only that word.
    if (bundle.len == 6 and head == 0x40008003 and bundle[1] == 0x1FD8A348 and bundle[2] == 0x180C0424 and bundle[3] == 0x10000006 and bundle[4] == 0x00000000 and bundle[5] == 0x0195C008) {
        if (state.p[7] != 0) state.pending_jmp_offset = -10;
        state.e[9] = (state.e[2] +% state.r[6]) & 0xFFFF;
        state.setA(6, (state.a[6] +% 1) & 0xFFFF);
        state.s[2] = 0;
        return;
    }
    // 1695 (kit 560): 00000003 60180002 18108000 49000008 00004829 201d0000 is 00000003 60000002 ..'s word
    // with the jump at + 6 (00000003 60300002 ..'s is + 0xC) and s5 <- e9 beside it.  Only that word.
    if (wordsEq(bundle, &.{ 0x00000003, 0x60180002, 0x18108000, 0x49000008, 0x00004829, 0x201D0000 })) {
        const e9 = state.e[9];
        try executeBundle(gpa, state, &.{ 0x00000003, 0x60180002, 0x18108000, 0x01000008, 0x00004001, 0x001D0000 });
        state.s[5] = @intCast(sx16To24(e9));
        return;
    }
    if (low5 == 0x03 and bundle.len >= 6) {
        try x03CondJump(state, bundle);
        // 1675 (kit 549, retracting 1325's single slot): 0d5001c3 00240040 18190000 00000000 00000000
        // 80008030 (jump +9 on p2 set) runs two delay bundles like the others.  In the slot of a taken jump
        // (4862ac2b) its second is the first bundle at that jump's target.
        try x03RYRead(state, bundle);
        const w4_mode: u32 = (bundle[4] >> 11) & 0x7;
        if (w4_mode == 5) {
            // The repeat class w2[31:29] = 011 runs the MAC row once and hangs later (673).
            if (bundle[2] >> 29 == 3) return RunError.UnknownForm;
            // The product low half runs beside the Xrd path (603), reading before it writes.
            if ((bundle[4] >> 7) & 0xF != 0 and (bundle[5] >> 6) & 1 == 1) return RunError.UnknownForm;
            // The w2[12:9] high dest is live here too (604, 605).
            const phi = try x03ProductHigh(state, bundle);
            const plo = try x03ProductLow(state, bundle);
            // 1238: with w5[19:18] = 2 or 3 (the tap's own is 1) and head[31:30] = 3 the tap
            // loaded X:[A1], not A<{w1[2:0], head[31:30]}>: refused.
            if ((bundle[5] >> 18) & 3 > 1 and head >> 30 != 0) return RunError.UnknownForm;
            // 1238: the head's ALU slot (x03.alu's fields) runs beside the tap, reading first.
            const alu = try x03AluValue(state, bundle);
            const e_pre = state.e;
            try execX03Xrd(gpa, state, bundle);
            try execX03Agu(gpa, state, bundle, e_pre);
            // 1157, 1158: p<w2[16:13]> <- 1 whatever the operands (A6 <- A14 + 0 with A14 = 0,
            // = A6, > 0, < 0; w2[16:13] = 5 moved it to p5).  Measured on that agu word only.
            const pd: u32 = (bundle[2] >> 13) & 0xF;
            if (pd != 0) state.p[pd] = 1;
            if (phi) |w| state.s[w.dest] = w.value;
            if (plo) |w| state.s[w.dest] = w.value;
            if (alu) |w| state.s[w.dest] = w.value;
            return;
        }
        if (w4_mode == 0) {
            try execX03Mode0(gpa, state, bundle);
            // w3[31] is the counter's index bit, not a repeat (679): one pass.  Loops are
            // x03CondJump's jumps.  With w2[28] = 1 the X store post-increments its A on every
            // pass (675, 679); the field is not separated from the jump.  The step is agu_xr
            // fn w2[26:22] with r = R<w5[25:22]>: 0 x + 1, 1 x - 1, 2 x + r, 3 x - r (741).
            if ((bundle[2] >> 28) & 1 == 1 and ((bundle[5] >> 18) & 3) == 3) {
                const fn_op: u32 = (bundle[2] >> 22) & 0x1F;
                if (fn_op > 3) return RunError.UnknownForm;
                const ai = x03AIndex(bundle);
                state.setA(ai, aguXrEval(fn_op, state.a[ai], state.r[(bundle[5] >> 22) & 0xF]));
            }
            return;
        }
        // Y path (w5[21] = 1): the read enters the 24-bit lane as D << 8;
        // mux 011 takes lane[15:0], mux 100 lane[16:1] (fact 236).
        // With w5[1] = 0 and w5[21] = 0 the lane takes yd instead of a fresh read (565).
        const yd_lane = (bundle[5] >> 1) & 1 == 0 and (bundle[5] >> 21) & 1 == 0;
        if ((w4_mode == 3 or w4_mode == 4) and ((bundle[5] >> 21) & 1 == 1 or yd_lane)) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const src_e: u32 = (bundle[3] >> 27) & 0xF;
            const d: u32 = (if (yd_lane) state.yd else state.getY(state.e[src_e]) orelse 0) & 0xFFFF;
            state.yd = d;
            const lane: u32 = (d << 8) & M24;
            const v: u32 = if (w4_mode == 3) lane & 0xFFFF else (lane >> 1) & 0xFFFF;
            if (dest_s != 0) state.s[dest_s] = v;
            return;
        }
        // w4 mux 001 / 010 with w5[29:28] = 11: s<w4[6:3]> <- Y:[e<w3[30:27]>] with w5[21],
        // else yd (602, 565's rule).  The fresh read sets yd (after 602).
        if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b11) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const fresh = (bundle[5] >> 21) & 1 == 1;
            const v: u32 = if (fresh) (state.getY(state.e[(bundle[3] >> 27) & 0xF]) orelse 0) & 0xFFFF else state.yd;
            if (fresh) state.yd = v;
            if (dest_s != 0) state.s[dest_s] = v;
            return;
        }
        // w4 mux 001 / 010 with w5[29:28] = 10: s<w4[6:3]> <- e<w3[30:27]>, or e<w3[26:23]>
        // with w1[8] (fact 190 / own-x03esrc; 519, 2 of 3 rows).
        if ((w4_mode == 1 or w4_mode == 2) and ((bundle[5] >> 28) & 0x3) == 0b10) {
            const dest_s: u32 = (bundle[4] >> 3) & 0xF;
            const alt = (bundle[1] >> 8) & 1 == 1;
            const src_e: u32 = if (alt) (bundle[3] >> 23) & 0xF else (bundle[3] >> 27) & 0xF;
            // 519: w1[8] with index 0 read 0x3422, not e0 (OPEN)
            if (alt and src_e == 0) return RunError.UnknownForm;
            if (dest_s != 0) state.s[dest_s] = state.e[src_e];
            return;
        }
    }
    // 0x01's head[31] is inert and head[30:27] is its R slot's y index (fact 320).
    if ((low5 == 0x00 or low5 == 0x01) and bundle.len == 7) {
        try execX00(gpa, state, bundle);
        // 1223: the x01 words with w3 = 0x000280A0, w4 = 0x00040002 (norm, selneg) also step
        // A5 by 2 (0x7FFE -> 0x8000, no wrap).  Which syllable does it is not isolated.
        if (low5 == 0x01 and bundle[3] == 0x000280A0 and bundle[4] == 0x00040002) state.setA(5, state.readA(5) +% 2);
        return;
    }
    if (low5 == 0x04 and bundle.len >= 6) {
        // 1044: a0000004 00000582 00060000 00280003 00102828 09404000, any p: s5 <- X:[A8] (A8 kept), e5 <-
        // R4, A3 <- A3 + 1, R5 <- the new A3, operands read first.  Only that word is admitted. 1802 (kit
        // 609): a0000004 00000582 .., the scaled pass's: s4 for s5 and R3 for R5.
        if (wordsEq(bundle, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000 })) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
            state.s[4] = x;
            state.e[5] = state.r[4];
            state.setA(3, a3);
            state.r[3] = a3;
            return;
        }
        if (head == 0xA0000004 and bundle[1] == 0x00000582 and bundle[2] == 0x00060000 and bundle[3] == 0x00280003 and bundle[4] == 0x00102828 and bundle[5] == 0x09404000) {
            const x: u32 = (state.readX(state.readA(8)) orelse 0) & M24;
            const r4: u32 = state.r[4];
            const a3: u32 = (state.readA(3) +% 1) & 0xFFFF;
            state.s[5] = x;
            state.e[5] = r4;
            state.setA(3, a3);
            state.r[5] = a3;
            return;
        }
        return execX04Agu(gpa, state, bundle);
    }
    if (low5 == 0x0E and bundle.len >= 2) {
        if (head >> 31 == 1) return execLd0e(gpa, state, bundle);
        if ((head >> 25) & 0x3F == 0x23) return execPsel(gpa, state, bundle);
        return execX0E(state, bundle);
    }

    const f = isa.classify(head) orelse return RunError.UnknownForm;

    const fi = (@intFromPtr(f) - @intFromPtr(isa.forms.ptr)) / @sizeOf(isa.Form);
    const run = form_handlers[fi] orelse return RunError.UnknownForm;
    return run(gpa, state, bundle);
}

test "ruleBundle names every word-exact rule's first word" {
    // Each `full and (...)` condition in executeSlotsImpl: its first-word literals, with the
    // second-word literals it fixes, must pass ruleBundle, or the lean instance drops the rule.
    const file = @embedFile("slots.zig");
    const lo = std.mem.indexOf(u8, file, "\nfn runSlots(").?;
    const src = file[0 .. lo + std.mem.indexOf(u8, file[lo..], "\n    const low5: u32 = head & 0x1F;").?];
    var n: usize = 0;
    var at: usize = lo;
    while (std.mem.indexOfPos(u8, src, at, "full and (")) |i| : (at = i + 1) {
        var depth: usize = 1;
        var j: usize = i + "full and (".len;
        while (depth > 0) : (j += 1) switch (src[j]) {
            '(' => depth += 1,
            ')' => depth -= 1,
            else => {},
        };
        try checkRuleCond(src[i..j]);
        n += 1;
    }
    try testing.expect(n > 100);
    for (routine444_words) |w| try testing.expect(ruleBundle(w));
    for ([_][2]u32{ .{ 0x80000015, 0xA36EE900 }, .{ 0xC0000015, 0xA56D5100 }, .{ 0xC0000015, 0xA36D5100 } }) |w|
        try testing.expect(ruleBundle(&w));
}

fn checkRuleCond(c: []const u8) !void {
    var heads: [16]u32 = undefined;
    var nh: usize = 0;
    var b1s: [16]u32 = undefined;
    var nb: usize = 0;
    var single = std.mem.indexOf(u8, c, "bundle.len == 1 ") != null;
    for ([_][]const u8{ "bundle[0] == ", "head == ", "wordsEq(bundle, &.{ ", "wordsEq(bundle, &.{" }) |needle| {
        var k: usize = 0;
        while (std.mem.indexOfPos(u8, c, k, needle)) |i| : (k = i + 1) {
            const h = litAt(c, i + needle.len) orelse continue;
            heads[nh] = h.v;
            nh += 1;
            if (std.mem.startsWith(u8, needle, "wordsEq")) {
                if (std.mem.startsWith(u8, c[h.end..], ", ")) {
                    if (litAt(c, h.end + 2)) |b| {
                        b1s[nb] = b.v;
                        nb += 1;
                    }
                } else single = true;
            }
        }
    }
    var k: usize = 0;
    while (std.mem.indexOfPos(u8, c, k, "bundle[1] == ")) |i| : (k = i + 1) {
        const b = litAt(c, i + "bundle[1] == ".len) orelse continue;
        b1s[nb] = b.v;
        nb += 1;
    }
    try testing.expect(nh > 0);
    for (heads[0..nh]) |h| {
        if (single or nb == 0) {
            try testing.expect(ruleBundle(&.{h}));
        } else for (b1s[0..nb]) |b| try testing.expect(ruleBundle(&.{ h, b }));
    }
}

/// A literal (0x hex or a bare 0) at c[i..], and where it ends.
fn litAt(c: []const u8, i: usize) ?struct { v: u32, end: usize } {
    var j = i;
    if (std.mem.startsWith(u8, c[i..], "0x")) {
        j += 2;
        while (j < c.len and std.ascii.isHex(c[j])) j += 1;
        return .{ .v = std.fmt.parseInt(u32, c[i + 2 .. j], 16) catch return null, .end = j };
    }
    if (c.len > i and c[i] == '0' and (c.len == i + 1 or !std.ascii.isAlphanumeric(c[i + 1]))) return .{ .v = 0, .end = i + 1 };
    return null;
}

test "x16 00200016 42046001 zeroes s1 and writes A2 <- A1 + R1 (fact 1038)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.a[1] = 0x210;
    state.r[1] = 0x3001;
    state.a[2] = 0x220;
    try executeBundle(testing.allocator, &state, &.{ 0x00200016, 0x42046001, 0x40000080 });
    try testing.expectEqual(@as(u32, 0), state.s[1]);
    try testing.expectEqual(@as(u32, 0x3211), state.a[2]);
}

test "x16 with S1 01005000 loads s1 from X:[A3] under p1 clear (fact 1039)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00200016, 0x01005000, 0x01FFE638 };
    state.a[3] = 0x777;
    try state.putX(testing.allocator, 0x777, 0x5A3C);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[1]);
    try testing.expectEqual(@as(u32, 0x777), state.a[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, -13), state.pending_jmp_offset); // 1767
}

test "40000015 a36a2181 loads s3, counts e4 and sets p1 while it is above 0 (1766)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[5] = 0xF00;
    state.e[4] = 2;
    try state.putX(testing.allocator, 0xF00, 0xFFD6B5);
    for ([_]u8{ 1, 0 }) |p| {
        try executeBundle(testing.allocator, &state, &.{ 0x40000015, 0xA36A2181 });
        try testing.expectEqual(p, state.p[1]);
    }
    try testing.expectEqual(@as(u32, 0xFFD6B5), state.s[3]);
}

test "x18 80800018 loads s4 from X:[A9 + e14] and steps A9 past it (fact 1040)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[9] = 0x290;
    state.e[14] = 0x10E0;
    state.p[2] = 1;
    try state.putX(testing.allocator, 0x1370, 0x4444);
    try executeBundle(testing.allocator, &state, &.{ 0x80800018, 0x80028024, 0x0000A97B, 0x00048100 });
    try testing.expectEqual(@as(u32, 0x4444), state.s[4]);
    try testing.expectEqual(@as(u32, 0x1371), state.a[9]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
}

test "x16 44029536 loads A4 with its immediate (fact 1041)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[4] = 0x240;
    try executeBundle(testing.allocator, &state, &.{ 0x44029536, 0x00040052, 0xE1A70019 });
    try testing.expectEqual(@as(u32, 0x14A9), state.a[4]);
}

test "x04 a0000004 loads s5 from X:[A8] and steps A3 into R5 (fact 1044)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[8] = 0x280;
    state.a[3] = 0x230;
    state.r[4] = 0x3004;
    try state.putX(testing.allocator, 0x280, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000 });
    try testing.expectEqual(@as(u32, 0x5A3C), state.s[5]);
    try testing.expectEqual(@as(u32, 0x3004), state.e[5]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x231), state.r[5]);
    try testing.expectEqual(@as(u32, 0x280), state.a[8]);
}

test "00000003 2000f300 negates s1 and copies A1 into A12 and A5 (fact 1053)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.e[2] = 0x1020;
    state.r[2] = 0x3002;
    state.a[1] = 0x210;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00 });
    try testing.expectEqual(@as(u32, 0xFEDD), state.s[1] & 0xFFFF);
    try testing.expectEqual(@as(u32, 0x4022), state.s[3]);
    try testing.expectEqual(@as(u32, 0x210), state.a[12]);
    try testing.expectEqual(@as(u32, 0x211), state.a[5]);
}

test "x18 8e000018 steps e6 and e3 with old values first (fact 1054)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[4] = 0x423;
    state.s[8] = 0x823;
    state.e[3] = 0x1030;
    state.e[6] = 0x1060;
    state.a[15] = 0x2F0;
    try executeBundle(testing.allocator, &state, &.{ 0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2 });
    try testing.expectEqual(@as(u32, 0x423), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1061), state.e[2]);
    try testing.expectEqual(@as(u32, 0x102F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x2F1), state.a[3]);
}

test "000000e2 00000110 reads a Y byte through e2 and sets p1 (fact 1055)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.e[6] = 0x1060;
    state.s[2] = 0x223;
    state.s[3] = 3;
    state.r[6] = 10;
    state.a[3] = 2;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[8]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x44), state.s[2]);
    try testing.expectEqual(@as(u32, 0x105F), state.e[6]);
    try testing.expectEqual(@as(u32, 0x3D0), state.a[15]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
}

test "000000e2 00000110's p1 is the e6 count-down test (fact 1063)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 }, .{ 0xFFFF, 0xFFFE, 0 }, .{ 0x7FFF, 0x7FFE, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[6] = c[0];
        state.p[1] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80 });
        try testing.expectEqual(c[1], state.e[6]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
    }
}

test "00000002 40000110 reads a Y byte through e2 and steps A3 into A2 (fact 1056)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[3] = 0x230;
    state.a[13] = 0x2D0;
    try state.putY(testing.allocator, 0x1020, 0x5A3C);
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x40000110, 0x03060000, 0x100309A3, 0x000A1808, 0x00001E00 });
    try testing.expectEqual(@as(u32, 0x5A3C00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x1021), state.e[2]);
    try testing.expectEqual(@as(u32, 0x231), state.a[3]);
    try testing.expectEqual(@as(u32, 0x501), state.a[2]);
}

test "c0000003 00002003 takes the low word of the doubled product and steps A12 (fact 1058)" {
    for ([_][3]u32{ .{ 0x123, 0x223, 0x4DB92 }, .{ 0x777, 0x223, 0x1FE68A }, .{ 0x123, 0x777, 0x10F88A }, .{ 0x47, 0x87, 0x4AE2 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[1] = c[0];
        state.s[2] = c[1];
        state.s[5] = 0x523;
        state.a[15] = 0x2F0;
        state.a[12] = 0x2C0;
        try state.putX(testing.allocator, 0x2F0, 0x5A3C);
        try executeBundle(testing.allocator, &state, &.{ 0xC0000003, 0x00002003, 0x01400A42, 0x0000300C, 0x00042A38, 0x00040102 });
        try testing.expectEqual(c[2], state.s[4]);
        try testing.expectEqual(@as(u32, 0x5A3C), state.s[7]);
        try testing.expectEqual(@as(u32, 0), state.s[5]);
        try testing.expectEqual(@as(u32, 0x2C2), state.a[12]);
    }
}

test "x18 0e000018 copies s6 into s2 and shifts s4 into s8 (facts 1059, 1757)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x623;
    state.s[3] = 0xFFFFFD;
    state.s[4] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x0E000018, 0x6804E800, 0x00040001, 0x81044118 });
    try testing.expectEqual(@as(u32, 0x623), state.s[2]);
    try testing.expectEqual(@as(u32, 0x800), state.s[8]);
}

test "00400010 65660013 loads e2 through itself from Y and s2 from X:[A12] (fact 1060)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x1020;
    state.a[12] = 0x777;
    try state.putY(testing.allocator, 0x1020, 0x6677);
    try state.putX(testing.allocator, 0x777, 0x31A);
    try executeBundle(testing.allocator, &state, &.{ 0x00400010, 0x65660013 });
    try testing.expectEqual(@as(u32, 0x6677), state.e[2]);
    try testing.expectEqual(@as(u32, 0x31A), state.s[2]);
}

test "00144610 401401e0 sets e3 to R2 + 0x1E00 (facts 1061, 1106)" {
    for ([_][2]u32{ .{ 0x3002, 0x4E02 }, .{ 0, 0x1E00 }, .{ 5, 0x1E05 }, .{ 0x1234, 0x3034 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.r[2] = c[0];
        state.r[3] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00144610, 0x401401E0 });
        try testing.expectEqual(c[1], state.e[3]);
    }
}

test "a 7-syllable word counts e5 down into p3, steps A7 and sets s3 (fact 1116)" {
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x3FE, 0x3FD, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[3] = 0x323;
        state.a[7] = 0x270;
        try executeBundle(testing.allocator, &state, &.{ 0x00004000, 0x00340000, 0x001CC400, 0x007000EF, 0x30000A0A, 0x4000000E, 0x00003002 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0x271), state.a[7]);
        try testing.expectEqual(@as(u32, 8), state.s[3]);
    }
}

test "01768800 00580098 ..'s group writes A8 <- 2 * A10 before 81248eac reads it (1397)" {
    const group = [_]u32{ 0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004, 0x00000017, 0x77018000, 0xA0000042, 0x81248EAC };
    for ([_]u32{ 0, 0x123 }) |a10| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.setA(10, a10);
        state.setA(8, 1);
        state.p[9] = 1; // 0x914 jumps on p9 (ctl 3, w4[31:28])
        var prog: [0x18]u32 = @splat(0x40000005);
        @memcpy(prog[0..group.len], &group);
        _ = try runLinear(testing.allocator, &state, &prog);
        try testing.expectEqual(2 * a10, state.readA(8));
        // 0x91E: p9 <- R2 0 >= A8, the new A8 (silicon's p9 1 with A10 0).
        try testing.expectEqual(@as(u8, @intFromBool(a10 == 0)), state.p[9]);
    }
}

test "x19 10a28819 jumps +0x123B loading e6, 10000016 jumps -5 on p2 with e2 - R2 (facts 1127-1131)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(?i32, 0x123B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4453), state.e[6]); // 1127's seeded frame: R2 + 0x1451
    var z = State{};
    defer z.deinit(testing.allocator);
    try executeBundle(testing.allocator, &z, &.{ 0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001 });
    try testing.expectEqual(@as(u32, 0x1451), z.e[6]); // 1321
    var b = State{};
    defer b.deinit(testing.allocator);
    b.e[2] = 0x1020;
    b.r[2] = 0x1234;
    for (1..16) |k| b.p[k] = @intFromBool(k != 2);
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, null), b.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0xFDEC), b.e[2]);
    b.p[2] = 1;
    try executeBundle(testing.allocator, &b, &.{ 0x10000016, 0x00000391, 0x61FEE001 });
    try testing.expectEqual(@as(?i32, -5), b.pending_jmp_offset);
}

test "the x18 c9800020 trio, 300001d6 and e848e1ac on both seed sets (facts 1132, 1133)" {
    for ([_]bool{ false, true }) |rs| {
        var st = State{};
        defer st.deinit(testing.allocator);
        for (1..16) |k| {
            const kk: u32 = @intCast(k);
            st.e[k] = if (rs) (0x2400 + 0x31 * kk) else (0x1000 + 0x10 * kk);
            st.a[k] = 0x200 + 0x10 * kk;
            st.r[k] = if (rs) (0x500 + 0x23 * kk) else (0x3000 + kk);
        }
        var a = st;
        try executeBundle(testing.allocator, &a, &.{ 0x00000018, 0xC9800020, 0x002180EE, 0x0C000101 });
        try testing.expectEqual(st.e[6] + 1, a.e[6]);
        try testing.expectEqual(st.e[11] - 1, a.e[11]);
        try testing.expectEqual(@as(u8, 1), a.p[2]);
        var b = st;
        try executeBundle(testing.allocator, &b, &.{ 0x300001D6, 0x00A04306, 0x60002103 });
        try testing.expectEqual(@as(u32, if (rs) 0x2AF8 else 0x4066), b.e[12]);
        var c = st;
        c.p[2] = 1;
        try executeBundle(testing.allocator, &c, &.{0xE848E1AC});
        try testing.expectEqual(@as(u32, if (rs) 0xFD54 else 0xD2DC), c.r[13]);
        try testing.expectEqual(@as(u8, 0), c.p[2]);
    }
}

test "3801e017 steps R7 down 0x3C and jumps back 4 on p2 (facts 1134, 1135)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[7] = 0x3007;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(u32, 0x2FCB), state.r[7]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x3801E017, 0x00003D90, 0x61FF2004 });
    try testing.expectEqual(@as(?i32, -4), state.pending_jmp_offset);
}

test "00000ff9 clears the scale factor Y:[e2] points at before e2 is loaded (fact 1789)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[2] = 0x13CE;
    try state.putY(testing.allocator, 0x13CE, 0x7D);
    try state.putY(testing.allocator, 0x7F, 0x55);
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0), state.getY(0x13CE) orelse 0xBAD);
    try testing.expectEqual(@as(u32, 0x55), state.getY(0x7F) orelse 0xBAD);
}

test "00000ff9 counts e9 down into p2 and 402c44c7's rop writes e2 (facts 1136, 1137)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
    try testing.expectEqual(@as(u32, 0x7F), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.e[6] = 0x1060;
    state.r[2] = 0x3002;
    try executeBundle(testing.allocator, &state, &.{0x402C44C7});
    try testing.expectEqual(@as(u32, 0x4062), state.e[2]);
    for ([_][2]u32{ .{ 1, 0 }, .{ 0, 0xFFFF } }) |c| {
        state.e[9] = c[0];
        state.p[2] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x00000FF9, 0x00240000, 0x17010993, 0x04000000 });
        try testing.expectEqual(c[1], state.e[9]);
        try testing.expectEqual(@as(u8, 0), state.p[2]);
    }
}

test "23000d00 and 40171012 on both seed sets (facts 1138, 1140)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2493;
    state.s[4] = 0x423;
    state.r[9] = 0x3009;
    try executeBundle(testing.allocator, &state, &.{ 0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470 });
    try testing.expectEqual(@as(u32, 0x2492), state.e[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
    try testing.expectEqual(@as(u32, 0), state.r[9]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    state.r[8] = 0x618;
    try executeBundle(testing.allocator, &state, &.{ 0x40171012, 0x2BAD8CD2 });
    try testing.expectEqual(@as(u32, 0x618), state.s[4]);
    try testing.expectEqual(@as(u32, 0x618), state.e[8]);
    try testing.expectEqual(@as(u32, 0x618), state.r[13]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
}

test "the x00 product word's Y:0 load, clears and p3 jump (facts 1142, 1143, 1145)" {
    const w = [_]u32{ 0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0x5A5B);
    state.s[7] = 0x6889;
    state.s[8] = 0x6778;
    state.p[8] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1F38), state.s[8]);
    try testing.expectEqual(@as(u32, 0x2A), state.s[7]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.r[8]);
    try testing.expectEqual(@as(u32, 0x5A5B), state.e[1]);
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[3] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x6EF), state.pending_jmp_offset);
}

test "x03.agu sets p<w2[16:13]>, x18.min sets p1 (fact 1158)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[14] = 0x100;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[7]);
    try testing.expectEqual(@as(u32, 0x100), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x00000002, 0x0140A000, 0x0400180E, 0x00006838, 0x00140102 });
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.s[5] = 5;
    try executeBundle(testing.allocator, &state, &.{ 0x4C000018, 0x00010500, 0x00004014, 0x61D53805 });
    try testing.expectEqual(@as(u8, 1), state.p[1]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
}

test "c0400668 changes nothing and 00000016 54640000 clears e6 and R7 (facts 1125, 1126)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{0xC0400668});
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
    try testing.expectEqual(@as(u32, 0), state.e[6]);
    try testing.expectEqual(@as(u32, 0), state.r[7]);
    try testing.expectEqual(@as(u32, 0x1050), state.e[5]);
    try testing.expectEqual(@as(u32, 0x3008), state.r[8]);
}

test "00000016 01181848 80012800 clears R3 and nothing else (00000016 01181848 .., 1398)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| {
        state.s[k] = 0x100 * @as(u32, @intCast(k)) + 0x23;
        state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
        state.setA(k, 0x200 + 0x10 * @as(u32, @intCast(k)));
        state.r[k] = 0x3000 + @as(u32, @intCast(k));
        state.p[k] = @intCast(k & 1);
    }
    const before = state;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(u32, 0), state.r[3]);
    var want = before.r;
    want[3] = 0;
    try testing.expectEqual(want, state.r);
    try testing.expectEqual(before.s, state.s);
    try testing.expectEqual(before.e, state.e);
    try testing.expectEqual(before.p, state.p);
    try testing.expectEqual(before.readA(12), state.readA(12));
}

test "00000016 01181848 80012800 jumps to q + 0x94 on p9 (00000016 01181848 .., 1399)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x01181848, 0x80012800 });
    try testing.expectEqual(@as(?i32, 0x94), state.pending_jmp_offset);
}

test "00000003 06000000 .. jumps q + 0x180 on p9 clear (1400, 1681)" {
    const w = [_]u32{ 0x00000003, 0x06000000, 0x10000000, 0x28200000, 0x00000000, 0x00224000 };
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, 0x180), clear.pending_jmp_offset);
    var set = State{};
    defer set.deinit(testing.allocator);
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14 }) |k| set.p[k] = 1;
    try executeBundle(testing.allocator, &set, &w);
    try testing.expectEqual(@as(?i32, null), set.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 9) null else 0x180), one.pending_jmp_offset);
    }
}

test "00e02ff8 48010004 ..: s7 <- e5, A8 <- 0x17F, jumps q + 0x32 on p4 set (1401, 1682)" {
    const w = [_]u32{ 0x00E02FF8, 0x48010004, 0x41900001, 0x00000200 };
    var state = State{};
    defer state.deinit(testing.allocator);
    for (1..16) |k| state.e[k] = 0x1000 + 0x10 * @as(u32, @intCast(k));
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14 }) |k| state.p[k] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[7]);
    try testing.expectEqual(@as(u32, 0x17F), state.readA(8));
    try testing.expectEqual(@as(?i32, 0x32), state.pending_jmp_offset);
    var clear = State{};
    defer clear.deinit(testing.allocator);
    try executeBundle(testing.allocator, &clear, &w);
    try testing.expectEqual(@as(?i32, null), clear.pending_jmp_offset);
    for (1..16) |k| {
        var one = State{};
        defer one.deinit(testing.allocator);
        one.p[k] = 1;
        try executeBundle(testing.allocator, &one, &w);
        try testing.expectEqual(@as(?i32, if (k == 4) 0x32 else null), one.pending_jmp_offset);
    }
}

test "00000003 00300120 .. crosses e3 / e4, clears s6, sets p9 (1402)" {
    const w = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[6] = 0x623;
    for ([_]u4{ 1, 2, 3, 4, 6, 8, 10, 12, 13, 14, 5 }) |k| state.p[k] = 1;
    const p_before = state.p;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1233), state.e[3]);
    try testing.expectEqual(@as(u32, 0x5001), state.e[4]);
    try testing.expectEqual(@as(u32, 0), state.s[6]);
    var want = p_before;
    want[9] = 1;
    try testing.expectEqual(want, state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    for ([_][2]u32{ .{ 0x0A03, 0x0A03 }, .{ 0x8123, 0xFF8123 } }) |c| {
        var all = State{};
        defer all.deinit(testing.allocator);
        all.p = @splat(1);
        all.e[3] = 0x1030;
        all.e[4] = 0x1040;
        try all.putY(testing.allocator, 0x1030, c[0]);
        try all.putY(testing.allocator, 0x1040, 0x0A04);
        try executeBundle(testing.allocator, &all, &w);
        try testing.expectEqual(c[1], all.s[6]);
        try testing.expectEqual(@as([16]u8, @splat(1)), all.p);
    }
}

test "190281e3 00180118 ..: s5 <- s6, s6 <- 0, e3 <- e4 + 1, e4 <- e3 - 1, p9 (1403)" {
    const w = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x5000;
    state.e[4] = 0x1234;
    state.s[5] = 0x523;
    state.s[6] = 0x623;
    state.p = @splat(1);
    try state.putY(testing.allocator, 0x1234, 0x8456);
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1235), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4FFF), state.e[4]);
    try testing.expectEqual(@as(u32, 0x623), state.s[5]);
    try testing.expectEqual(@as(u32, 0xFF8456), state.s[6]);
    try testing.expectEqual(@as([16]u8, @splat(1)), state.p);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "990281e3 a0000119 .. shifts Y:[e3] through s6 / s5, looping on p9 (1404, mk185)" {
    const w = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const cases = [_]struct { p9: u8, e4: u32, s5: u32, s6: u32, e3: u32, e4_out: u32, a6: u32, p9_out: u8 }{
        .{ .p9 = 0, .e4 = 2, .s5 = 0x666, .s6 = 0x1110, .e3 = 0x1011, .e4_out = 1, .a6 = 0x261, .p9_out = 1 },
        .{ .p9 = 1, .e4 = 0, .s5 = 0x1110, .s6 = 0x1111, .e3 = 0x1012, .e4_out = 0xFFFE, .a6 = 0x262, .p9_out = 0 },
        .{ .p9 = 1, .e4 = 2, .s5 = 0x1111, .s6 = 0x1112, .e3 = 0x1013, .e4_out = 0xFFFF, .a6 = 0x263, .p9_out = 0 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x1000 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x1010;
        state.e[4] = c.e4;
        state.setA(6, 0x260);
        state.s[5] = 0x555;
        state.s[6] = 0x666;
        state.p[9] = c.p9;
        try executeBundle(testing.allocator, &state, &w);
        try testing.expectEqual(c.s5, state.s[5]);
        try testing.expectEqual(c.s6, state.s[6]);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.e4_out, state.e[4]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.p9_out, state.p[9]);
    }
}

test "a2000010 be07636d: e11 - 1, e13 <- e15 + R1, no jump (1414, mk197)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[11] = 0x500;
    state.e[13] = 0x1234;
    state.e[15] = 0x2345;
    state.r[1] = 0x3001;
    try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
    try testing.expectEqual(@as(u32, 0x4FF), state.e[11]);
    try testing.expectEqual(@as(u32, 0x5346), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "18176ef0 41860000: e7 <- Y[e7], e12 <- R11 - 1 (1443, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x2869, 0x10);
    state.e[7] = 0x2869;
    state.r[11] = 0xB0;
    try executeBundle(testing.allocator, &state, &.{ 0x18176EF0, 0x41860000 });
    try testing.expectEqual(@as(u32, 0x10), state.e[7]);
    try testing.expectEqual(@as(u32, 0xAF), state.e[12]);
}

test "40054e0f a25e0961: R1 <- 0x2A70, e12 + 1 (1438, 1442, mk219, mk227)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x40054E0F, 0xA25E0961 });
    try testing.expectEqual(@as(u32, 0x2A70), state.r[1]);
    try testing.expectEqual(@as(u32, 0x10C1), state.e[12]);
}

test "026003f7 4283ca00 .. / 00000019 00040000 .. / 1142a817 b20ce19c ..: e14 and the band's last line (1446 - 1448, mk233 - mk235)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[10] = 4;
    state.r[1] = 0x2A70;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 3), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 2), state.e[14]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    try testing.expectEqual(@as(?u32, 0x1F), state.getY(0x2A70));
    state.setA(1, 0x210);
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 3), state.e[12]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[14]);
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    for (0x2A70..0x2A74) |a| try testing.expectEqual(@as(?u32, 0x1F), state.getY(@intCast(a)));
    try testing.expectEqual(@as(?u32, null), state.getY(0x2A74));
    try testing.expectEqual(@as(u32, 0x2A73), state.e[10]);
    try testing.expectEqual(@as(u32, 0x213), state.readA(1));
}

test "1142a817 b20ce19c ..: e12 + 1; 1c833543 00000140 .. loops on itself (1436, 1437, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[12] = 0x123;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x124), state.e[12]);
    const w1c833543 = [_]u32{ 0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(u32, 0x100F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1081), state.e[8]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w1c833543);
    try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
}

test "84a00013 23ac6102: R1 <- e13 + R3; 00000d40 001c0140 .. swaps e1 / e8 (1433, 1434, mk223)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[13] = 0x11F;
    state.r[3] = 0x30;
    try executeBundle(testing.allocator, &state, &.{ 0x84A00013, 0x23AC6102 });
    try testing.expectEqual(@as(u32, 0x14F), state.r[1]);
    const w00000d40 = [_]u32{ 0x00000D40, 0x001C0140, 0x28010018, 0x80800183, 0x40000231, 0x4F800018, 0x00707062 };
    state.e[1] = 0x1010;
    state.e[8] = 0x1080;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(u32, 0x107F), state.e[1]);
    try testing.expectEqual(@as(u32, 0x1011), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(8));
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    try executeBundle(testing.allocator, &state, &w00000d40);
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "kit readout: k << 28 | 01500017 copies R6 <- A_k (1477)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(5, 0x250);
    try executeBundle(testing.allocator, &state, &.{ 0x51500017, 0x40000000, 0x400000C0 });
    try testing.expectEqual(@as(u32, 0x250), state.r[6]);
}

test "cea294d4 0a400759 reads no stream bit: A7 <- 0x14A6, s5 <- e2, p kept (1482, mk316)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.stream_on = true;
    try state.queueStream(testing.allocator, &.{0xFF});
    state.e[2] = 0x1020;
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0xCEA294D4, 0x0A400759 });
    try testing.expectEqual(@as(u32, 0x14A6), state.a[7]);
    try testing.expectEqual(@as(u32, 0x1020), state.s[5]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(usize, 0), state.stream_bit);
}

test "005001c3 00480008 ..: e1 <- Y[e1], p3 <- 1, jump + 0x12 on p3 (1469, mk284 - mk292)" {
    for ([_]u8{ 0, 1 }) |p3| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x2EC4, 0x77);
        state.e[1] = 0x2EC4;
        state.p[3] = p3;
        try executeBundle(testing.allocator, &state, &.{ 0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010 });
        try testing.expectEqual(@as(u32, 0x77), state.e[1]);
        try testing.expectEqual(@as(u8, 1), state.p[3]);
        try testing.expectEqual(if (p3 != 0) @as(?i32, 0x12) else null, state.pending_jmp_offset);
    }
}

test "42e40227: e1 += 1, R11 <- e1 (1470, mk295)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 5;
    state.r[11] = 0x20;
    try executeBundle(testing.allocator, &state, &.{0x42E40227});
    try testing.expectEqual(@as(u32, 6), state.e[1]);
    try testing.expectEqual(@as(u32, 6), state.r[11]);
}

test "the mid / side pass turns (M, S) into (M + S, M - S) (1770 - 1772)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x10);
    state.r[3] = 0x400;
    state.r[12] = 0x800;
    state.setA(5, 0x70);
    try executeBundle(testing.allocator, &state, &.{ 0x04406014, 0xC2000518 });
    try executeBundle(testing.allocator, &state, &.{ 0x04418014, 0xC2000510 });
    try testing.expectEqual(@as(u32, 0x480), state.readA(3));
    try testing.expectEqual(@as(u32, 0x880), state.readA(2));
    try state.putX(testing.allocator, 0x480, 0x500);
    try state.putX(testing.allocator, 0x880, 0x700);
    try executeBundle(testing.allocator, &state, &.{ 0xC0000015, 0xA56D5100 });
    try executeBundle(testing.allocator, &state, &.{ 0x80800010, 0x61640000 });
    try testing.expectEqual(@as(u32, 0x500), state.s[2]);
    try testing.expectEqual(@as(u32, 0x700), state.s[4]);
    state.s[1] = 0xC00;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000019, 0x10048141, 0x00C60000, 0x00018010 });
    try testing.expectEqual(@as(?u32, 0xC00), state.getX(0x480));
    try testing.expectEqual(@as(u32, 0xFFFE00), state.s[1]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(3));
}

test "the escape: codebook 11 clears p1 at 6a000019 000a0215 .., the pair's stores and loop (1784 to 1786)" {
    const gpa = testing.allocator;
    for ([_]u32{ 10, 11 }) |book| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[10] = book;
        try executeBundle(gpa, &state, &.{ 0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005 });
        try testing.expectEqual(@as(u8, @intFromBool(book != 11)), state.p[1]);
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[11] = 0x2A70;
    state.s[2] = 0xC;
    try executeBundle(gpa, &state, &.{ 0x1C000016, 0x00F50000, 0xE9750002 });
    try testing.expectEqual(@as(?u32, 0xC), state.getY(0x2A70));
    state.e[15] = 0xFFF4;
    state.p[1] = 1;
    try executeBundle(gpa, &state, &.{ 0x00000016, 0x90000008, 0x61F9E017 });
    try testing.expectEqual(@as(u32, 0xFFFFF4), state.s[2]);
    try testing.expectEqual(@as(?i32, -25), state.pending_jmp_offset);
}

test "the escape: the prefix's length from the stream position, then that many bits (1787, 1788)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0xA5, 0x3C });
    state.stream_bit = 3;
    try executeBundle(gpa, &state, &.{0x43020445});
    try testing.expectEqual(@as(u32, 3), state.s[4]);
    state.s[2] = 5;
    try executeBundle(gpa, &state, &.{0x40091445});
    try testing.expectEqual(@as(u32, 0x5), state.s[2]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 1;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
    state.p[2] = 0;
    try executeBundle(gpa, &state, &.{ 0x4140002E, 0x0204E000 });
    try testing.expectEqual(@as(usize, 9), state.stream_bit);
}

test "the fill element: p8 on a count of 15, then an 8-bit read (1782, 1783)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.appendSlice(gpa, &.{ 0x12, 0x34 });
    state.s[6] = 15;
    state.s[7] = 15;
    try executeBundle(gpa, &state, &.{0x60B5396D});
    try testing.expectEqual(@as(u8, 0), state.p[8]);
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0x12), state.s[7]);
    state.p[8] = 1;
    try executeBundle(gpa, &state, &.{ 0x4000000E, 0x08748700 });
    try testing.expectEqual(@as(u32, 0), state.s[7]);
    try testing.expectEqual(@as(usize, 8), state.stream_bit);
}

test "00007ff9 00540005 .. stores the channels' common exponent at e6 (1769)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[6] = 0x13C9;
    state.s[1] = 0x13;
    try executeBundle(testing.allocator, &state, &.{ 0x00007FF9, 0x00540005, 0x05010001, 0x0C560000 });
    try testing.expectEqual(@as(?u32, 0x13), state.getY(0x13C9));
}

test "18c5daf7 c00e0000 .. / 00c5d899 02142000 .. / 1c000015 26c383a0: the pass test (1471 - 1473, mk294 - mk299)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.r[11] = 5;
    state.r[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x18C5DAF7, 0xC00E0000, 0x8360040A });
    try testing.expectEqual(@as(u32, 0x2ED7), state.e[4]);
    try testing.expectEqual(@as(u32, 5), state.s[6]);
    try testing.expectEqual(@as(u32, 5), state.readA(12));
    for ([_][2]u32{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 1 }, .{ 0x2C0, 1 } }) |c| {
        state.setA(12, c[0]);
        state.e[1] = 3;
        state.s[6] = 7;
        try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
        try testing.expectEqual(@as(?u32, 7), state.getY(0x2ED7));
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
        try testing.expectEqual(@as(u32, 3), state.s[6]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
    state.r[6] = 0x3006; // 1773
    state.e[1] = 3;
    try executeBundle(testing.allocator, &state, &.{ 0x00C5D899, 0x02142000, 0x25010016, 0x09C63001 });
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    for ([_][2]u8{ .{ 1, 0 }, .{ 0, 1 } }) |c| {
        state.p[4] = c[0];
        state.p[3] = 1 - c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x1C000015, 0x26C383A0 });
        try testing.expectEqual(c[1], state.p[3]);
        try testing.expectEqual(@as(?u32, 3), state.getY(0x2EC4));
    }
}

test "0d0999cb: p3 <- p3 & p8 (1465, mk276)" {
    for ([_][3]u8{ .{ 1, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{0x0D0999CB});
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(c[1], state.p[8]);
    }
}

test "618000eb / 6040d9eb: jump when p8 is clear (1474, 1475, mk305 - mk308)" {
    for ([_]u8{ 0, 1 }) |p8| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[8] = p8;
        try executeBundle(testing.allocator, &state, &.{0x618000EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 7) else null, state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        try executeBundle(testing.allocator, &state, &.{0x6040D9EB});
        try testing.expectEqual(if (p8 == 0) @as(?i32, 0x6CF) else null, state.pending_jmp_offset);
    }
}

test "9c05d895 660003c0: e1 <- 0x2EC4, p3 <- !p8 (1464, mk272 - mk293)" {
    for ([_][3]u8{ .{ 1, 1, 0 }, .{ 0, 1, 0 }, .{ 1, 0, 1 }, .{ 0, 0, 1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[3] = c[0];
        state.p[8] = c[1];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D895, 0x660003C0 });
        try testing.expectEqual(c[2], state.p[3]);
        try testing.expectEqual(@as(u32, 0x2EC4), state.e[1]);
    }
}

test "300000f6 17065380 ..: s6 <- e8 - R6, s7 <- s7 >> s6 (1462, 1746, mk271)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 9;
    state.r[6] = 0xFFE4;
    state.s[7] = 0x723;
    state.s[6] = 0x623;
    try executeBundle(testing.allocator, &state, &.{ 0x300000F6, 0x17065380, 0x6E002034 });
    try testing.expectEqual(@as(u32, 0x25), state.s[6]);
    try testing.expectEqual(@as(u32, 0), state.s[7]);
}

test "00c00019 66041006 .. / 00e00018 08428004 ..: X[A12] <- s6, A12 <- A8; s7 <- X[A12] (1460, 1461, mk269, mk270)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putX(testing.allocator, 0x480, 0x1111);
    try state.putX(testing.allocator, 0x481, 0x2222);
    state.s[6] = 0x55;
    state.e[3] = 0x1F;
    state.r[6] = 0xFFE4;
    state.setA(12, 0x480);
    state.setA(8, 0x481);
    state.e[1] = 0x2A71;
    try executeBundle(testing.allocator, &state, &.{ 0x00C00019, 0x66041006, 0x02D80000, 0x06543000 });
    try testing.expectEqual(@as(?u32, 0x55), state.getX(0x480));
    try testing.expectEqual(@as(u32, 3), state.s[6]);
    try testing.expectEqual(@as(u32, 0x481), state.readA(12));
    try executeBundle(testing.allocator, &state, &.{ 0x00E00018, 0x08428004, 0x0002AC00, 0x02040000 });
    try testing.expectEqual(@as(u32, 0x2222), state.s[7]);
    try testing.expectEqual(@as(u32, 0x2A72), state.e[1]);
    try testing.expectEqual(@as(u32, 0x482), state.readA(8));
}

test "1d0330e3 00000018 ..: s6 <- s7 >> s6 rounded, e3 <- Y[e1], a jump to itself on p4 (1457, 1746)" {
    const w1d0330e3 = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010 };
    for ([_][3]u32{
        .{ 0x2929DC, 3, 0x05253C }, .{ 0x2929DC, 5, 0x01494F },   .{ 0xF9A680, 1, 0xFCD340 },
        .{ 0xF9A680, 3, 0xFF34D0 }, .{ 0xF9A680, 0xB, 0xFFFF35 }, .{ 0x005175, 1, 0x0028BB },
        .{ 0x005175, 0xA, 0x14 },   .{ 0x000123, 0xA, 0 },        .{ 0x005175, 0, 0x5175 },
        .{ 0x005175, 0x623, 0 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        try state.putY(testing.allocator, 0x1010, 0x6601);
        state.e[1] = 0x1010;
        state.e[5] = 0x1050;
        state.s[7] = c[0];
        state.s[6] = c[1];
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(c[2], state.s[6]);
        try testing.expectEqual(@as(u32, 0x6601), state.e[3]);
        try testing.expectEqual(@as(u32, 0x104F), state.e[5]);
        try testing.expectEqual(@as(u8, 1), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(?i32, 0), state.pending_jmp_offset);
        state.pending_jmp_offset = null;
        state.e[5] = 0;
        try executeBundle(testing.allocator, &state, &w1d0330e3);
        try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
        try testing.expectEqual(@as(u8, 0), state.p[4]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "1c007ff6 10870606 ..: s6 <- -s6, A12 <- A8, e8 <- 0x3FF (1456, mk258)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[6] = 0x1F;
    state.setA(8, 0x480);
    try executeBundle(testing.allocator, &state, &.{ 0x1C007FF6, 0x10870606, 0x4C000140 });
    try testing.expectEqual(@as(u32, 0xFFFFE1), state.s[6]);
    try testing.expectEqual(@as(u32, 0x480), state.readA(12));
    try testing.expectEqual(@as(u32, 0x3FF), state.e[8]);
}

test "10c00137 9006a800 ..: e5 <- e8 - 1, e8 <- 9, s6 <- e3 + R6 (1455, mk256, mk257)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x2800;
    state.e[3] = 0x1030;
    state.r[6] = 0x46;
    state.setA(8, 0x280);
    try executeBundle(testing.allocator, &state, &.{ 0x10C00137, 0x9006A800, 0x8C080839 });
    try testing.expectEqual(@as(u32, 0x27FF), state.e[5]);
    try testing.expectEqual(@as(u32, 9), state.e[8]);
    try testing.expectEqual(@as(u32, 0x281), state.readA(8));
    try testing.expectEqual(@as(u32, 0x1076), state.s[6]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
}

test "00000122 00000108 ..: e1 + 1, R6 <- s6 + 3, s7 <- X[A12] (1454, mk251 - mk255)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x2A70;
    state.s[6] = 0x1F;
    state.setA(12, 0x2C0);
    try state.putX(testing.allocator, 0x2C0, 0x2208);
    try executeBundle(testing.allocator, &state, &.{ 0x00000122, 0x00000108, 0x40000000, 0x08300000, 0x18182838, 0x80004A0C });
    try testing.expectEqual(@as(u32, 0x2A71), state.e[1]);
    try testing.expectEqual(@as(u32, 0x22), state.r[6]);
    try testing.expectEqual(@as(u32, 0x2208), state.s[7]);
}

test "00200014 b2e40f02: e7 + 1, R2 <- e7 + 1 (1430, 1444, mk220, mk231)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[7] = 3;
    state.s[1] = 0x64;
    try executeBundle(testing.allocator, &state, &.{ 0x00200014, 0xB2E40F02 });
    try testing.expectEqual(@as(u32, 4), state.e[7]);
    try testing.expectEqual(@as(u32, 4), state.r[2]);
    try testing.expectEqual(@as(u32, 0), state.s[1]);
}

test "a run of words: a signed minimum over Y[e2 ..] (1449, mk237 - mk239)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    for (0..10) |i| try state.putY(testing.allocator, @intCast(0x2A70 + i), @intCast((0x10000 - (i + 1)) & 0xFFFF));
    state.e[2] = 0x2A70;
    state.e[9] = 5;
    const w0000000300340108 = [_]u32{ 0x00000003, 0x00340108, 0x78008000, 0x14800000, 0x00004834, 0x30310000 };
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &w0000000300340108));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &w0000000300340108);
    try testing.expectEqual(@as(u32, 0x2A78), state.e[8]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[6]);
    try testing.expectEqual(@as(u32, 0xFFFFF8), state.s[7]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2A70), state.e[1]);
    try testing.expectEqual(@as(u8, 0), state.p[4]);
    try testing.expectEqual(@as(?i32, 0x16), state.pending_jmp_offset);
}

test "a run of words: the 14012808 fall-through (1424 - 1428, mk215, mk216)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 5;
    state.setA(1, 0x300);
    state.e[3] = 0x2000;
    state.e[7] = 0x20;
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0x00040000, 0xAE010EE3, 0x15201980 });
    try testing.expectEqual(@as(u32, 6), state.r[3]);
    try testing.expectEqual(@as(u8, 1), state.p[5]);
    state.p[5] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x1142A817, 0xB20CE19C, 0x40002C00 });
    try testing.expectEqual(@as(u32, 0x300), state.readA(5));
    try testing.expectEqual(@as(u8, 0), state.p[5]); // 1523: e14 0 -> 0xFFFF, not > 0
    try executeBundle(testing.allocator, &state, &.{0x40C00748});
    state.r[2] = 0x20;
    try executeBundle(testing.allocator, &state, &.{ 0x000001C0, 0xCCF00318, 0x00008243, 0x20000001, 0x02000060, 0x00200008, 0x00000000 });
    try testing.expectEqual(@as(u32, 0x2020), state.e[3]);
    try testing.expectEqual(@as(u32, 0x2020), state.r[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try testing.expectEqual(@as(?i32, -0xCC4), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    state.r[11] = 0xB0;
    state.e[7] = 4;
    try executeBundle(testing.allocator, &state, &.{0x42ED60E7});
    try testing.expectEqual(@as(u32, 0xB4), state.r[11]);
}

test "a2000010 be07636d: p1 <- (new e11 > 0) (1429, mk217)" {
    for ([_][2]u32{ .{ 2, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[11] = c[0];
        state.p[1] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0xA2000010, 0xBE07636D });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[1]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "840c3592 a0128510: A1 + 1, e10 <- e12; 02c02012 a0000003: A6 <- 0 (1422, 1423, 1435, mk215, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.setA(6, 0x260);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x840C3592, 0xA0128510 });
    try executeBundle(testing.allocator, &state, &.{ 0x02C02012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(u32, 0), state.readA(6));
}

test "026003f7 4283ca00 ..: s3 <- 0x1F, A1 + 1, e10 <- e12 (1421, 1435, mk214, mk224)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[3] = 0x1023;
    state.setA(1, 0x210);
    state.e[10] = 0x10A0;
    state.e[12] = 0x10C0;
    try executeBundle(testing.allocator, &state, &.{ 0x026003F7, 0x4283CA00, 0x8C0A0AC0 });
    try testing.expectEqual(@as(u32, 0x1F), state.s[3]);
    try testing.expectEqual(@as(u32, 0x211), state.readA(1));
    try testing.expectEqual(@as(u32, 0x10C0), state.e[10]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "4c2e2107: s3 <- e8 - R1 (1418, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[8] = 0x64;
    state.r[1] = 1;
    try executeBundle(testing.allocator, &state, &.{0x4C2E2107});
    try testing.expectEqual(@as(u32, 0x63), state.s[3]);
}

test "9c05d935 24000506: p2 <- 1, e13 <- 0x2EC9 (1419, mk203)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x9C05D935, 0x24000506 });
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(u32, 0x2EC9), state.e[13]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "b0a07fd3 20001200: e9 <- 0x3FE, A1 <- A12 (1417, 1518)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[9] = 0x2ED3;
    state.setA(1, 0x500);
    state.setA(12, 0x160);
    try executeBundle(testing.allocator, &state, &.{ 0xB0A07FD3, 0x20001200 });
    try testing.expectEqual(@as(u32, 0x3FE), state.e[9]);
    try testing.expectEqual(@as(u32, 0x160), state.readA(1));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "70848017 43000140 ..: R2 <- -e10, A9 <- R2 + A7, jump back on p2 (1416, mk200)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[2] = 0x1234;
    state.e[10] = 0x10A0;
    state.setA(7, 0x270);
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xEF60), state.r[2]);
    try testing.expectEqual(@as(u32, 0x14A4), state.readA(9));
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[2] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x70848017, 0x43000140, 0x41FB4644 });
    try testing.expectEqual(@as(u32, 0xF1D0), state.readA(9));
    try testing.expectEqual(@as(?i32, -0x13), state.pending_jmp_offset);
}

test "078001c3 00000050 ..: R2 <- s1, e10 <- s1, A3 <- A1, p2 (1415, mk198)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[1] = 0x123;
    state.setA(1, 0x210);
    state.e[12] = 2;
    try executeBundle(testing.allocator, &state, &.{ 0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410 });
    try testing.expectEqual(@as(u32, 0x123), state.r[2]);
    try testing.expectEqual(@as(u32, 0x123), state.e[10]);
    try testing.expectEqual(@as(u32, 0x210), state.readA(3));
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "9c000016 00850003 .. stores Y:[e5] <- s7, e8 <- s15 (1413, mk196)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[5] = 0x2ECC;
    state.e[8] = 0x2EC9;
    state.s[7] = 0x723;
    state.s[15] = 0xF23;
    try executeBundle(testing.allocator, &state, &.{ 0x9C000016, 0x00850003, 0xFEB50007 });
    try testing.expectEqual(@as(?u32, 0x723), state.getY(0x2ECC));
    try testing.expectEqual(@as(u32, 0xF23), state.e[8]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
}

test "4c054e17 c037281e ..'s p4 is the decremented e9 > 0 (1407, mk196)" {
    for ([_][2]u32{ .{ 0x3FE, 1 }, .{ 1, 0 }, .{ 0, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[9] = c[0];
        state.p[4] = 1;
        try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[4]);
    }
}

test "0c054e17 18069200 ..: A6 <- A12, e3 <- 0x2A70, e4 - 1, p9 (1408, mk187)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(12, 0x2C0);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x0C054E17, 0x18069200, 0x80540300 });
    try testing.expectEqual(@as(u32, 0x2C0), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[3]);
    try testing.expectEqual(@as(u32, 0x103F), state.e[4]);
    try testing.expectEqual(@as(u8, 1), state.p[9]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "0000f800 01800018 ..: s7 <- 0x1F, e3 <- Y:[e3], jumps to q + 0x60 on p4 (1409, mk189, kit 596)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x2EC7;
    try state.putY(testing.allocator, 0x2EC7, 0x4321);
    state.r[3] = 0x3003;
    state.e[5] = 0x2ECC;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(u32, 0x1F), state.s[7]);
    try testing.expectEqual(@as(u32, 0x4321), state.e[3]);
    try testing.expectEqual(@as(u32, 0x3003), state.r[3]);
    try testing.expectEqual(@as(u32, 0x2ECC), state.e[5]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C });
    try testing.expectEqual(@as(?i32, 0x60), state.pending_jmp_offset);
}

test "4c054e17 c037281e ..: A6 <- R3, e2 <- 0x2A70, e9 - 1, p4 (1407, mk186)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.r[3] = 0x3003;
    state.e[9] = 0x1090;
    try executeBundle(testing.allocator, &state, &.{ 0x4C054E17, 0xC037281E, 0x81699200 });
    try testing.expectEqual(@as(u32, 0x3003), state.readA(6));
    try testing.expectEqual(@as(u32, 0x2A70), state.e[2]);
    try testing.expectEqual(@as(u32, 0x108F), state.e[9]);
    try testing.expectEqual(@as(u8, 1), state.p[4]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
}

test "a run of words: the loop runs E + p9-at-0xA16 steps (1411, mk192, mk193)" {
    const a16 = [_]u32{ 0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000 };
    const w190281e3 = [_]u32{ 0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000 };
    const a22 = [_]u32{ 0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000 };
    const a28 = [_]u32{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 };
    const cases = [_]struct { p9: u8, e: u32, e3: u32, a6: u32 }{
        .{ .p9 = 0, .e = 0x20, .e3 = 0x2A92, .a6 = 0x4A1 },
        .{ .p9 = 1, .e = 0x20, .e3 = 0x2A93, .a6 = 0x4A2 },
        .{ .p9 = 1, .e = 5, .e3 = 0x2A78, .a6 = 0x487 },
        .{ .p9 = 1, .e = 1, .e3 = 0x2A74, .a6 = 0x483 },
    };
    for (cases) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (0..0x40) |i| try state.putY(testing.allocator, 0x2A70 + @as(u32, @intCast(i)), 0x1100 + @as(u32, @intCast(i)));
        state.e[3] = 0x2A70;
        state.e[4] = c.e;
        state.setA(6, 0x480);
        state.p[9] = c.p9;
        for ([_][]const u32{ &a16, &w190281e3, &a22, &a28 }) |b| try executeBundle(testing.allocator, &state, b);
        try testing.expectEqual(c.e3, state.e[3]);
        try testing.expectEqual(c.a6, state.readA(6));
        try testing.expectEqual(c.e3 - 0x1971, state.s[6]);
        try testing.expectEqual(@as(u8, 0), state.p[9]);
    }
    var dead = State{};
    defer dead.deinit(testing.allocator);
    dead.e[3] = 0x2A70;
    dead.e[4] = 0x20;
    dead.p[9] = 1;
    for ([_][]const u32{ &a16, &w190281e3, &a22 }) |b| try executeBundle(testing.allocator, &dead, b);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &dead, &.{0x40000005}));
}

test "1e000019 500d0603 .. steps A6, 86000019 00061214 .. loads e4 <- R3 + 0x13C8 (1405, 1406)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(6, 0x260);
    state.e[3] = 0x1030;
    state.e[4] = 0x1040;
    try executeBundle(testing.allocator, &state, &.{ 0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030 });
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
    try testing.expectEqual(@as(u32, 0x1040), state.e[4]);
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x43CB), state.e[4]);
    state.r[3] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x86000019, 0x00061214, 0x09E42000, 0x21D38000 });
    try testing.expectEqual(@as(u32, 0x13C8), state.e[4]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
    try testing.expectEqual(@as(u32, 0x261), state.readA(6));
}

test "00000016 54640000 4002e740 sets p1 and moves no other p (1388, mk161)" {
    for ([_]u8{ 0, 1 }) |p| {
        for ([_]u32{ 0x13CE, 0, 0x8000 }) |e6| {
            var state = State{};
            defer state.deinit(testing.allocator);
            for (1..16) |k| state.p[k] = p;
            state.e[6] = e6;
            state.r[7] = 0x3007;
            try executeBundle(testing.allocator, &state, &.{ 0x00000016, 0x54640000, 0x4002E740 });
            var want: [16]u8 = @splat(p);
            want[0] = 1;
            want[1] = 1;
            try testing.expectEqual(want, state.p);
            try testing.expectEqual(@as(u32, 0), state.e[6]);
        }
    }
}

test "00000019 c5d80000 jumps back 0xE8A and 80000019 60004200 sets e1 <- e4 - 1, clears p6 (facts 1119, 1124, 1492)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try executeBundle(testing.allocator, &state, &.{ 0x00000019, 0xC5D80000, 0x84040003, 0xA2000038 });
    try testing.expectEqual(@as(?i32, -0xE8A), state.pending_jmp_offset);
    var b = State{};
    defer b.deinit(testing.allocator);
    for (1..16) |k| b.p[k] = 1;
    b.e[1] = 0x1010;
    b.e[4] = 0x1040;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0x103F), b.e[1]);
    b.e[4] = 0;
    try executeBundle(testing.allocator, &b, &.{ 0x80000019, 0x60004200, 0x0101A701, 0x89D58000 });
    try testing.expectEqual(@as(u32, 0xFFFF), b.e[1]);
    for (1..16) |k| try testing.expectEqual(@as(u8, if (k == 6) 0 else 1), b.p[k]);
}

test "A16 loads from Y:[e1] (fact 1118)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x700, 0x0ABC);
    state.e[1] = 0x700;
    try executeBundle(testing.allocator, &state, &.{0x8018202B});
    try testing.expectEqual(@as(u32, 0x0ABC), state.a[16]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8018204B}));
}

test "9c05d7f5 sets p8 to NOT p12 (fact 1116)" {
    for ([_][3]u8{ .{ 0, 0, 1 }, .{ 0, 1, 1 }, .{ 1, 0, 0 }, .{ 1, 1, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.p[12] = c[0];
        state.p[8] = c[1];
        try executeBundle(testing.allocator, &state, &.{ 0x9C05D7F5, 0x300003E0 });
        try testing.expectEqual(c[2], state.p[8]);
        try testing.expectEqual(@as(u32, 0x2EBF), state.e[1]);
    }
}

test "80025416 jumps +32 on p3 alone and writes e3 <- 0x12A0 (facts 1114, 1491)" {
    for ([_]struct { mask: u16, taken: bool }{
        .{ .mask = 1 << 3, .taken = true },
        .{ .mask = 0b1110, .taken = true },
        .{ .mask = 1 << 1, .taken = false },
        .{ .mask = 1 << 2, .taken = false },
        .{ .mask = (1 << 5) | (1 << 9), .taken = false },
        .{ .mask = (1 << 14) | (1 << 15), .taken = false },
        .{ .mask = 0, .taken = false },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| state.p[k] = @intCast((c.mask >> @intCast(k)) & 1);
        state.pc = 0xC51;
        try executeBundle(testing.allocator, &state, &.{ 0x80025416, 0x01180019, 0x80004000 });
        try testing.expectEqual(if (c.taken) @as(?i32, 32) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x12A0), state.e[3]);
    }
}

test "00200018 40030030 counts e5 down into p3 and clears s1 (fact 1113)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.s[1] = 0x77;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x40030030, 0x00028055, 0x00000000 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[3]);
        try testing.expectEqual(@as(u32, 0), state.s[1]);
    }
}

test "00200018 1a428000 walks e9 to e3 + R3 (fact 1111)" {
    for ([_][3]u32{ .{ 0x1030, 0x3003, 0x4033 }, .{ 0x2000, 0x3003, 0x5003 }, .{ 0x1030, 0, 0x1030 }, .{ 0x1500, 0x42, 0x1542 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = c[0];
        state.r[3] = c[1];
        state.e[9] = 0x1541;
        try executeBundle(testing.allocator, &state, &.{ 0x00200018, 0x1A428000, 0x0002A700, 0x06001800 });
        try testing.expectEqual(c[2], state.e[9]);
    }
}

test "40008003 jumps back on p7 and walks e9 to e2 + R6 (facts 1110, 1111)" {
    for ([_]u8{ 0, 1 }) |p7| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.pc = 0x155F;
        state.p[7] = p7;
        state.e[2] = 0x2000;
        state.r[6] = 0x3006;
        state.a[6] = 0x260;
        state.s[2] = 0x223;
        try executeBundle(testing.allocator, &state, &.{ 0x40008003, 0x1FD8A348, 0x180C0424, 0x10000006, 0x00000000, 0x0195C008 });
        try testing.expectEqual(if (p7 == 1) @as(?i32, -10) else null, state.pending_jmp_offset);
        try testing.expectEqual(@as(u32, 0x5006), state.e[9]);
        try testing.expectEqual(@as(u32, 0x261), state.a[6]);
        try testing.expectEqual(@as(u32, 0), state.s[2]);
    }
}

test "80000003 40000191 sets e2 to R3 + 1 whatever e2 and R4 held (fact 1112)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 4, 5 }, .{ 0x100, 0x101 }, .{ 0x42, 0x43 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[3] = c[0];
        state.r[4] = 0x1234;
        state.e[2] = 0x3F;
        state.e[5] = 2;
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[2]);
    }
}

test "80000003 40000191 counts e5 down and sets p7 to the new e5 > 0 (fact 1110)" {
    for ([_][3]u32{ .{ 2, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 0xFFFF, 0 }, .{ 0xFFFF, 0xFFFE, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[5] = c[0];
        state.p[7] = @intCast(1 - c[2]);
        try executeBundle(testing.allocator, &state, &.{ 0x80000003, 0x40000191, 0x0140E000, 0xCA801C07, 0x00045812, 0x00FC0100 });
        try testing.expectEqual(c[1], state.e[5]);
        try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[7]);
    }
}

test "00000002 00002098 sets e3 to R1 and clears s4 (fact 1106)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    state.r[1] = 0x3001;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800 });
    try testing.expectEqual(@as(u32, 0x3001), state.e[3]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "00000396 copies e5 into s2, flips s3 bit 0 and jumps on p1 (facts 1065, 1084)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    const w = [_]u32{ 0x00000396, 0x93100008, 0x6609E012 };
    state.e[5] = 0x1050;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 0x1050), state.s[2]);
    try testing.expectEqual(@as(u32, 0x322), state.s[3]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.s[3] = 0;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(u32, 1), state.s[3]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &w);
    try testing.expectEqual(@as(?i32, 0x27), state.pending_jmp_offset);
}

test "x18 80a00018 clears s5 and copies e6 and A5 (fact 1066)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.e[6] = 0x1060;
    state.a[5] = 0x250;
    try executeBundle(testing.allocator, &state, &.{ 0x80A00018, 0x01430001, 0x00028000, 0x0C528000 });
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x1060), state.e[5]);
    try testing.expectEqual(@as(u32, 0x250), state.a[3]);
}

test "an x16 loads s8 through A13 (fact 1073)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[13] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x01000016, 0x01005000, 0x01FFFCD8 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[8]);
}

test "1d0330e3 00000018 .. on p4 runs the next two bundles e5 + 1 times (1459, kit 268)" {
    const inc1: u32 = 0x40000007 | 1 << 22 | 14 << 17 | 1 << 13;
    const inc2: u32 = 0x40000007 | 2 << 22 | 14 << 17 | 2 << 13;
    const inc3: u32 = 0x40000007 | 3 << 22 | 14 << 17 | 3 << 13;
    const prog = [_]u32{ 0x1D0330E3, 0x00000018, 0xB0008000, 0x8A800000, 0x00004002, 0x00310010, inc1, inc2, inc3 };
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0, 0);
    state.p[4] = 1;
    state.e[5] = 2;
    _ = try runFrom(testing.allocator, &state, &prog, 0, 200);
    try testing.expectEqual(@as(u32, 3), state.r[1]);
    try testing.expectEqual(@as(u32, 3), state.r[2]);
    try testing.expectEqual(@as(u32, 1), state.r[3]);
    try testing.expectEqual(@as(u32, 0xFFFF), state.e[5]);
}

test "the headroom scan keeps the peak, and 449a416d tells which pass scans (facts 1799 - 1801)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.s[1] = 0xFFFD00;
    state.e[5] = 2;
    try executeBundle(gpa, &state, &.{ 0x078081D5, 0xC40AA800 });
    try testing.expectEqual(@as(u32, 0x300), state.s[1]);
    try testing.expectEqual(@as(u32, 1), state.e[5]);
    try testing.expectEqual(@as(u8, 1), state.p[2]);
    state.s[5] = 0x200;
    state.setA(3, 0x100);
    try state.putX(gpa, 0x100, 0x123);
    try executeBundle(gpa, &state, &.{ 0x8E82AD57, 0x7802A021, 0xC2054540 });
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    try testing.expectEqual(@as(u32, 0x123), state.s[1]);
    try testing.expectEqual(@as(u8, 0), state.p[2]);
    try executeBundle(gpa, &state, &.{0xC682AD45});
    try testing.expectEqual(@as(u32, 0x300), state.s[5]);
    state.s[8] = 1;
    for ([_]u32{ 0, 1 }) |s3| {
        state.s[3] = s3;
        try executeBundle(gpa, &state, &.{0x449A416D});
        try testing.expectEqual(@as(u8, @intCast(1 - s3)), state.p[1]);
    }
}

test "the scan's peak is a signed maximum (fact 1800, kit 613)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0x100, 0x200, 0x200 }, .{ 0x200, 0x100, 0x200 }, .{ 0xFFFF00, 0x80, 0x80 }, .{ 0x100, 0xFFFF00, 0x100 }, .{ 0x800000, 0x100, 0x100 }, .{ 0xABCDEF, 0x0F0F0F, 0x0F0F0F } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.s[1] = c[0];
        state.s[5] = c[1];
        try executeBundle(gpa, &state, &.{0xC682AD45});
        try testing.expectEqual(c[2], state.s[5]);
    }
}

test "88a73804 00c80508 .. jumps to the overlap-add on p1 (fact 1805)" {
    const gpa = testing.allocator;
    for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.p[1] = p;
        try executeBundle(gpa, &state, &.{ 0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000 });
        try testing.expectEqual(@as(?i32, if (p == 1) 0x32 else null), state.pending_jmp_offset);
    }
}

test "c923016d sets p2 to s4 <= 0, signed 16 (facts 1074, 1107)" {
    for ([_][2]u32{ .{ 0, 1 }, .{ 0x8000, 1 }, .{ 0xFFFF, 1 }, .{ 1, 0 }, .{ 0x423, 0 }, .{ 0x7FFF, 0 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.s[4] = c[0];
        state.s[6] = 0x623;
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(testing.allocator, &state, &.{0xC923016D});
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try testing.expectEqual(@as(u8, 0), state.p[1]);
    }
}

test "04000019 00044400 .. and 00000016 01000040 .. leave for the short windows' header when R2 is 0 (facts 1811, 1812)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 1, 0 }, .{ 0x1122, 0 }, .{ 0x3002, 0 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.r[2] = c[0];
        state.p[2] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x04000019, 0x00044400, 0x00000008, 0x27B00000 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[2]);
        try executeBundle(gpa, &state, &.{ 0x00000016, 0x01000040, 0x20008A1C });
        try testing.expectEqual(@as(?i32, if (c[1] == 1) 0x45 else null), state.pending_jmp_offset);
    }
}

test "the grouping loop: windows left, the jump over a new group's store (facts 1816, 1817)" {
    const gpa = testing.allocator;
    for ([_][3]u32{ .{ 0, 0xFFFF, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 1 }, .{ 0x8000, 0x7FFF, 1 } }) |c| {
        for ([_]u8{ 0, 1 }) |p| {
            var state = State{};
            defer state.deinit(gpa);
            state.e[4] = c[0];
            state.p[1] = p;
            try executeBundle(gpa, &state, &.{ 0x00000817, 0x30004008, 0x4001C400 });
            try testing.expectEqual(c[1], state.e[4]);
            try testing.expectEqual(@as(u8, @intCast(c[2])), state.p[1]);
            try testing.expectEqual(@as(?i32, if (p == 0) 7 else null), state.pending_jmp_offset);
        }
    }
    var state = State{};
    defer state.deinit(gpa);
    state.e[2] = 0x14D4;
    state.s[4] = 3;
    try executeBundle(gpa, &state, &.{ 0x00040450, 0x40174000 });
    try testing.expectEqual(@as(u32, 0x14D5), state.e[2]);
    try testing.expectEqual(@as(u32, 3), state.getY(0x14D4).?);
}

test "00018410 00020000 reads a flag a pass and repeats on p4 (fact 1818)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.stream_on = true;
    try state.stream.append(gpa, 0xA0);
    for ([_]u8{ 1, 1, 0 }, [_]u32{ 1, 0, 1 }) |p, bit| {
        state.p[4] = p;
        state.pending_jmp_offset = null;
        try executeBundle(gpa, &state, &.{ 0x00018410, 0x00020000 });
        try testing.expectEqual(bit, state.s[3]);
        try testing.expectEqual(@as(?i32, if (p == 1) 0 else null), state.pending_jmp_offset);
    }
}

test "3e240c74 loads s8 from Y:[e3] << 8 and sets e6 to e3 + 1 (facts 1107, 1809)" {
    for ([_][2]u32{ .{ 0x1234, 0x123400 }, .{ 0x4321, 0x432100 }, .{ 0x7FFF, 0x7FFF00 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[3] = 0x1E12;
        state.s[8] = 0x823;
        try state.putY(testing.allocator, 0x1E12, c[0]);
        try executeBundle(testing.allocator, &state, &.{ 0x3E240C74, 0xDB320D2C });
        try testing.expectEqual(c[1], state.s[8]);
        try testing.expectEqual(@as(u32, 0x1E13), state.e[6]);
        try testing.expectEqual(@as(u32, 0x1E12), state.e[3]);
    }
}

test "the A <- Y:[e] form loads A<head[19:15]> through e<head[8:5]> (fact 1108)" {
    for ([_]struct { w: u32, a: u5, e: u4 }{
        .{ .w = 0x8014A0EB, .a = 9, .e = 7 },
        .{ .w = 0x8013A18B, .a = 7, .e = 12 },
        .{ .w = 0x8016212B, .a = 12, .e = 9 },
        .{ .w = 0x8010A04B, .a = 1, .e = 2 },
        .{ .w = 0x8010A0CB, .a = 1, .e = 6 },
        .{ .w = 0x8017202B, .a = 14, .e = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        for (1..16) |k| {
            state.e[k] = @intCast(0x800 + k);
            try state.putY(testing.allocator, @intCast(0x800 + k), @intCast(0xA000 + k));
        }
        state.a[3] = 0xBEEF;
        try executeBundle(testing.allocator, &state, &.{c.w});
        try testing.expectEqual(@as(u32, 0xA000) + c.e, state.a[c.a]);
        if (c.a != 3) try testing.expectEqual(@as(u32, 0xBEEF), state.a[3]);
    }
}

test "the A <- Y:[e] form loads A9 through e13 and refuses A18+ (facts 1108, 1118, 1134, 1481)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.putY(testing.allocator, 0x10D0, 0xE20D);
    state.e[13] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8014A1AB});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[9]);
    state.e[1] = 0x10D0;
    try executeBundle(testing.allocator, &state, &.{0x8018A02B});
    try testing.expectEqual(@as(u32, 0xE20D), state.a[17]);
    try testing.expectError(RunError.UnknownForm, executeBundle(testing.allocator, &state, &.{0x8019202B}));
}

test "A11 loads from Y:[e1] in the 1090 form (fact 1107)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8015A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[11]);
}

test "9ca00012 changes no register (fact 1077)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.s[3] = 0x323;
    try executeBundle(testing.allocator, &state, &.{ 0x9CA00012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try testing.expectEqual(@as(u32, 0x323), state.s[3]);
}

test "an x16 loads s3 through A1 like 1073's s8 through A13 (facts 1073, 1076)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[1] = 0x777;
    state.s[8] = 0x823;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[3]);
    try testing.expectEqual(@as(u32, 0x823), state.s[8]);
    state.p[1] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00600016, 0x01005000, 0x01FFFC18 });
    try testing.expectEqual(@as(?i32, -2), state.pending_jmp_offset); // 1767
}

test "x18 1e200018 accumulates on s12, adds s7 + s10 and loads s1 through A8 (facts 1075, 1752)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[7] = 0x823;
    state.s[10] = 0x923;
    state.s[12] = 0xC23;
    state.a[8] = 0x777;
    try state.putX(testing.allocator, 0x777, 0xFDA9);
    try executeBundle(testing.allocator, &state, &.{ 0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39 });
    try testing.expectEqual(@as(u32, 0xC23), state.s[7]);
    try testing.expectEqual(@as(u32, 0x1146), state.s[10]);
    try testing.expectEqual(@as(u32, 0xFDA9), state.s[1]);
}

test "9c406012 adds R3 into A7 and 0680000e halves s2 (facts 1081, 1082)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.a[6] = 0x260;
    state.a[7] = 0x270;
    state.r[3] = 0x3003;
    state.s[2] = 0x223;
    state.s[4] = 0x423;
    try executeBundle(testing.allocator, &state, &.{ 0x9C406012, 0xA0000003 });
    try testing.expectEqual(@as(u32, 0x3273), state.a[7]);
    try testing.expectEqual(@as(u32, 0x260), state.a[6]);
    try executeBundle(testing.allocator, &state, &.{ 0x0680000E, 0x20156200 });
    try testing.expectEqual(@as(u32, 0x111), state.s[2]);
    try testing.expectEqual(@as(u32, 0), state.s[4]);
}

test "A8 loads from Y:[e3] (fact 1088)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x1030, 0xE203);
    try executeBundle(testing.allocator, &state, &.{0x8014206B});
    try testing.expectEqual(@as(u32, 0xE203), state.a[8]);
    try testing.expectEqual(@as(u32, 0x1030), state.e[3]);
}

test "A5 loads from Y:[e1] in the 1090 form (fact 1102)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x801;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8012A02B});
    try testing.expectEqual(@as(u32, 0x4321), state.a[5]);
    try testing.expectEqual(@as(u32, 0), state.a[15]);
}

test "A2 loads from Y:[e1] in the 1090 form (fact 1105)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x800;
    try state.putY(testing.allocator, 0x800, 0x1234);
    try state.putY(testing.allocator, 0x801, 0x4321);
    try executeBundle(testing.allocator, &state, &.{0x8011202B});
    try testing.expectEqual(@as(u32, 0x1234), state.a[2]);
    try testing.expectEqual(@as(u32, 0), state.a[5]);
}

test "00000010 a0064240 decrements e2 and sets p1 to the new e2 > 0 (facts 1101, 1104)" {
    for ([_]struct { e2: u32, p1: u8, e2_new: u32, p1_new: u8 }{
        .{ .e2 = 7, .p1 = 1, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 7, .p1 = 0, .e2_new = 6, .p1_new = 1 },
        .{ .e2 = 1, .p1 = 1, .e2_new = 0, .p1_new = 0 },
        .{ .e2 = 0, .p1 = 0, .e2_new = 0xFFFF, .p1_new = 0 },
        .{ .e2 = 0x88, .p1 = 0, .e2_new = 0x87, .p1_new = 1 },
    }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.e[2] = c.e2;
        state.p[1] = c.p1;
        state.e[3] = 0x55;
        try executeBundle(testing.allocator, &state, &.{ 0x00000010, 0xA0064240 });
        try testing.expectEqual(c.e2_new, state.e[2]);
        try testing.expectEqual(c.p1_new, state.p[1]);
        try testing.expectEqual(@as(u32, 0x55), state.e[3]);
        try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    }
}

test "A15 loads from Y:[e1] in 1088's form (fact 1090)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.e[1] = 0x14EF;
    state.e[3] = 0x1030;
    try state.putY(testing.allocator, 0x14EF, 0x0008);
    try executeBundle(testing.allocator, &state, &.{0x8017A02B});
    try testing.expectEqual(@as(u32, 0x0008), state.a[15]);
    try testing.expectEqual(@as(u32, 0), state.a[8]);
}

test "10808017 20000000 .. adds R8 into A1 or jumps - 0x207 on p9, 00000017 96330060 .. adds R4 or jumps - 0x21B on !p4 (1494-1497)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.setA(1, 0x210);
    state.r[8] = 0x3008;
    state.e[3] = 0x1030;
    state.r[4] = 0x3004;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.p[4] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
    try testing.expectEqual(@as(u32, 0x4034), state.s[3]);
    state.p[9] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x10808017, 0x20000000, 0x417E4611 });
    try testing.expectEqual(@as(?i32, -0x207), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x3218), state.readA(1));
    state.pending_jmp_offset = null;
    state.p[4] = 0;
    try executeBundle(testing.allocator, &state, &.{ 0x00000017, 0x96330060, 0x41794408 });
    try testing.expectEqual(@as(?i32, -0x21B), state.pending_jmp_offset);
    try testing.expectEqual(@as(u32, 0x4034), state.e[3]);
}

test "609e1017 00000d32 .. writes e4 and R1 <- R12 + 0x13C2, 16 bits, off p6 (1498)" {
    for ([_][2]u32{ .{ 0, 0x13C2 }, .{ 0x100, 0x14C2 }, .{ 0x7FFF, 0x93C1 }, .{ 0xFFFF, 0x13C1 } }) |c| {
        var state = State{};
        defer state.deinit(testing.allocator);
        state.r[12] = c[0];
        try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
        try testing.expectEqual(c[1], state.e[4]);
        try testing.expectEqual(c[1], state.r[1]);
    }
}

test "00000003 07880000 .. loads Y:[e4] into s7, R4, A4 and jumps + 0x1E2 on p6; 609e1017 00000d32 .. jumps + 7 on p6 (1499, 1500)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x8000);
    state.e[4] = 0x900;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(u32, 0xFF8000), state.s[7]);
    try testing.expectEqual(@as(u32, 0x8000), state.r[4]);
    try testing.expectEqual(@as(u32, 0x8000), state.readA(4));
    try testing.expectEqual(@as(u8, 1), state.p[8]);
    try testing.expectEqual(@as(?i32, null), state.pending_jmp_offset);
    state.p[6] = 1;
    try executeBundle(testing.allocator, &state, &.{ 0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020 });
    try testing.expectEqual(@as(?i32, 0x1E2), state.pending_jmp_offset);
    state.pending_jmp_offset = null;
    try executeBundle(testing.allocator, &state, &.{ 0x609E1017, 0x00000D32, 0x6001E004 });
    try testing.expectEqual(@as(?i32, 7), state.pending_jmp_offset);
}

test "1ca00018 0013e306 .. moves s5 to s3, clears s5 and steps A12 (1501)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    state.s[3] = 0x323;
    state.setA(12, 0x2C0);
    try executeBundle(testing.allocator, &state, &.{ 0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0), state.s[5]);
    try testing.expectEqual(@as(u32, 0x2C1), state.readA(12));
}

test "5405db10 e00c5a9a moves s5 to s3 and loads e4 <- 0x2ED8 (1502)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    state.s[5] = 0x523;
    try executeBundle(testing.allocator, &state, &.{ 0x5405DB10, 0xE00C5A9A });
    try testing.expectEqual(@as(u32, 0x523), state.s[3]);
    try testing.expectEqual(@as(u32, 0x2ED8), state.e[4]);
}

test "10946890 4016010b loads A4 <- Y:[e4], e4 <- R3 + 0x10B1; 8016310b loads e8 and A12 <- Y:[e8] (1503, 1504)" {
    var state = State{};
    defer state.deinit(testing.allocator);
    try state.y_mem.put(testing.allocator, 0x900, 0x1234);
    state.e[4] = 0x900;
    state.r[3] = 0x3003;
    try executeBundle(testing.allocator, &state, &.{ 0x10946890, 0x4016010B });
    try testing.expectEqual(@as(u32, 0x1234), state.readA(4));
    try testing.expectEqual(@as(u32, 0x40B4), state.e[4]);
    state.e[8] = 0x900;
    try executeBundle(testing.allocator, &state, &.{0x8016310B});
    try testing.expectEqual(@as(u32, 0x1234), state.e[8]);
    try testing.expectEqual(@as(u32, 0x1234), state.readA(12));
}

test "the flag saves: s<k> goes to Y:[e1] and takes !p<m> (facts 1674, 1678, 1792)" {
    const gpa = testing.allocator;
    const Case = struct { w: [2]u32, s: usize, p: usize };
    for ([_]Case{
        .{ .w = .{ 0x9C45D175, 0x20438C00 }, .s = 2, .p = 1 },
        .{ .w = .{ 0x9C85D7D5, 0x20839400 }, .s = 4, .p = 2 },
        .{ .w = .{ 0x9CA5D6F5, 0x20A38C00 }, .s = 5, .p = 1 },
        .{ .w = .{ 0x9DE5D595, 0x21E39C00 }, .s = 15, .p = 3 },
        .{ .w = .{ 0x9DE5D535, 0x21E3AC00 }, .s = 15, .p = 5 },
    }) |c| for ([_]u8{ 0, 1 }) |p| {
        var state = State{};
        defer state.deinit(gpa);
        state.e[1] = 0x2A80;
        state.s[c.s] = 0x1234;
        @memset(&state.p, 1 - p);
        state.p[c.p] = p;
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(@as(?u32, 0x1234), state.getY(0x2A80));
        try testing.expectEqual(@as(u32, 1 - p), state.s[c.s]);
    };
}

test "0045d0b9 48010008 .. saves the flag 9c45d175 20438c00 took (fact 1794)" {
    const gpa = testing.allocator;
    var state = State{};
    defer state.deinit(gpa);
    state.e[1] = 0x2E87;
    state.p[1] = 0;
    state.setA(2, 0x1450);
    try executeBundle(gpa, &state, &.{ 0x9C45D175, 0x20438C00 });
    try executeBundle(gpa, &state, &.{ 0x0045D0B9, 0x48010008, 0x00004202, 0x62510000 });
    try testing.expectEqual(@as(?u32, 1), state.getY(0x2E8B));
    try testing.expectEqual(@as(u32, 0x1450), state.s[2]);
    try testing.expectEqual(@as(u32, 0x2E85), state.e[1]);
}

test "2c000019 00060c16 .. clears p6 only on A8 = 8 (fact 1793, kit 611)" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 0, 1 }, .{ 3, 1 }, .{ 8, 0 }, .{ 0x280, 1 } }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        state.setA(8, c[0]);
        state.p[6] = @intCast(1 - c[1]);
        try executeBundle(gpa, &state, &.{ 0x2C000019, 0x00060C16, 0x00022000, 0x21E40004 });
        try testing.expectEqual(@as(u8, @intCast(c[1])), state.p[6]);
    }
}

test "00025536 01080002 .. and 80025516 01080000 .. load e4 and e1 and jump back (fact 1796)" {
    const gpa = testing.allocator;
    const Case = struct { w: [3]u32, e: usize, v: u32, at: i32, to: i32 };
    for ([_]Case{
        .{ .w = .{ 0x00025536, 0x01080002, 0x81FA6400 }, .e = 4, .v = 0x12A9, .at = 0x1F29, .to = 0x1C5B },
        .{ .w = .{ 0x80025516, 0x01080000, 0x81FA3800 }, .e = 1, .v = 0x12A8, .at = 0x1F3B, .to = 0x1C57 },
    }) |c| {
        var state = State{};
        defer state.deinit(gpa);
        try executeBundle(gpa, &state, &c.w);
        try testing.expectEqual(c.v, state.e[c.e]);
        try testing.expectEqual(c.to - c.at, @as(i32, @intCast(state.pending_jmp_offset.?)));
    }
}
