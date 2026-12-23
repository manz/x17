//! Which bundles the word-exact rules name, and the order the rules run in.

const std = @import("std");
const testing = std.testing;

const blocks_zig = @import("blocks.zig");
const routine444_words = blocks_zig.routine444_words;
const words1708 = blocks_zig.words1708;
const words1715 = blocks_zig.words1715;
const words1719 = blocks_zig.words1719;
const words1722 = blocks_zig.words1722;
const words1730 = blocks_zig.words1730;

const late_zig = @import("late.zig");
const Late = late_zig.Late;

const rules_band_zig = @import("rules_band.zig");
const bandLimits = rules_band_zig.bandLimits;
const bandStarts = rules_band_zig.bandStarts;
const bandWidth = rules_band_zig.bandWidth;
const crossedCounts = rules_band_zig.crossedCounts;
const quantLoops = rules_band_zig.quantLoops;
const repeatStores = rules_band_zig.repeatStores;
const shiftWords = rules_band_zig.shiftWords;

const rules_beside_zig = @import("rules_beside.zig");
const bandLoads = rules_beside_zig.bandLoads;
const besideForms = rules_beside_zig.besideForms;
const copiesAndShifts = rules_beside_zig.copiesAndShifts;
const countsAndReads = rules_beside_zig.countsAndReads;
const immediates = rules_beside_zig.immediates;
const orsAndCounts = rules_beside_zig.orsAndCounts;
const peakAndLoads = rules_beside_zig.peakAndLoads;
const productsBeside = rules_beside_zig.productsBeside;
const savedFlags = rules_beside_zig.savedFlags;

const rules_block_zig = @import("rules_block.zig");
const blockWords = rules_block_zig.blockWords;
const countsBeside = rules_block_zig.countsBeside;
const groupLoop = rules_block_zig.groupLoop;
const ringAndEscape = rules_block_zig.ringAndEscape;
const routineWords = rules_block_zig.routineWords;
const streamReads = rules_block_zig.streamReads;

const rules_words_zig = @import("rules_words.zig");
const callsAndWindows = rules_words_zig.callsAndWindows;
const countsAndMoves = rules_words_zig.countsAndMoves;
const jumpsOnFlags = rules_words_zig.jumpsOnFlags;
const loadsBeside = rules_words_zig.loadsBeside;
const scaleWords = rules_words_zig.scaleWords;
const tailCounts = rules_words_zig.tailCounts;
const transformWords = rules_words_zig.transformWords;

const state_zig = @import("state.zig");
const RunError = state_zig.RunError;
const State = state_zig.State;

/// Whether some word-exact rule of the full instance names this bundle's first word (with its
/// second, where the rule fixes one).
pub fn ruleBundle(bundle: []const u32) bool {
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
pub fn savesFlag(bundle: []const u32) bool {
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

// The rules, in the order they run.  Each group is true when it did the whole bundle; the ones that
// only add writes return nothing.  Many read the state before a later one writes it: keep the order.

/// The rules ahead of everything, an empty bundle included.
pub fn beforeAll(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    if (bundle.len == 0) return false;
    if (try ringAndEscape(gpa, state, bundle, late)) return true;
    if (try countsBeside(state, bundle, late)) return true;
    if (try groupLoop(gpa, state, bundle, late)) return true;
    if (try streamReads(gpa, state, bundle, late)) return true;
    if (try blockWords(gpa, state, bundle, late)) return true;
    routineWords(state, bundle, late);
    return false;
}

/// The words read whole, ahead of the slots.
pub fn callWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32) RunError!bool {
    return try callsAndWindows(gpa, state, bundle) or try jumpsOnFlags(state, bundle);
}

pub fn loopWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    return try loadsBeside(gpa, state, bundle, late) or
        try countsAndMoves(state, bundle) or
        try tailCounts(state, bundle) or
        try scaleWords(gpa, state, bundle) or
        try transformWords(gpa, state, bundle) or
        try crossedCounts(state, bundle);
}

pub fn bandWords(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    return try quantLoops(gpa, state, bundle) or
        try bandLimits(gpa, state, bundle) or
        try bandWidth(gpa, state, bundle) or
        try shiftWords(gpa, state, bundle) or
        try repeatStores(gpa, state, bundle) or
        try bandStarts(state, bundle, late);
}

/// What a word writes beside its slots, and the last words read whole.
pub fn besideSlots(gpa: std.mem.Allocator, state: *State, bundle: []const u32, late: *Late(true)) RunError!bool {
    if (try countsAndReads(state, bundle, late)) return true;
    if (try immediates(state, bundle, late)) return true;
    savedFlags(state, bundle, late);
    bandLoads(state, bundle, late);
    peakAndLoads(state, bundle, late);
    try productsBeside(gpa, state, bundle, late);
    if (try copiesAndShifts(gpa, state, bundle)) return true;
    if (try orsAndCounts(state, bundle)) return true;
    besideForms(state, bundle, late);
    return false;
}

test "ruleBundle names every word-exact rule's first words" {
    // A rule's words are the `wordsEq(bundle` lists (or a table's `.w = `) of the rule files: the
    // first of each, with the second where there is one, must pass ruleBundle, or the lean instance
    // drops the rule.  Outside transform.zig no rule compares its first word any other way.
    var n: usize = 0;
    for ([_][]const u8{ @embedFile("rules_block.zig"), @embedFile("rules_words.zig"), @embedFile("rules_band.zig"), @embedFile("rules_beside.zig"), @embedFile("transform.zig") }, 0..) |file, fi| {
        const src = file[0 .. std.mem.indexOf(u8, file, "\ntest \"") orelse file.len];
        if (fi < 4) for ([_][]const u8{ "head == 0x", "(bundle[0] == 0x", " bundle[0] == 0x" }) |other| {
            var at: usize = 0;
            while (std.mem.indexOfPos(u8, src, at, other)) |i| : (at = i + 1) {
                const h = litAt(src, i + other.len - 2).?;
                errdefer std.debug.print("0x{X:0>8} compared outside wordsEq\n", .{h.v});
                try testing.expect(namedWhole(src, src[i + other.len - 2 .. h.end]));
            }
        };
        for ([_][]const u8{ "wordsEq(bundle, &.{", "wordsEq(bundle[0..1], &.{", "wordsEq(bundle[0..2], &.{", "wordsEq(bundle[0..3], &.{", ".w = .{" }) |list| {
            var at: usize = 0;
            while (std.mem.indexOfPos(u8, src, at, list)) |i| : (at = i + 1) {
                var j = i + list.len;
                if (src[j] == ' ') j += 1;
                const h = litAt(src, j) orelse continue;
                errdefer std.debug.print("ruleBundle does not name 0x{X:0>8}\n", .{h.v});
                const second = if (std.mem.startsWith(u8, src[h.end..], ", ")) litAt(src, h.end + 2) else null;
                try testing.expect(if (second) |s| ruleBundle(&.{ h.v, s.v }) else ruleBundle(&.{h.v}));
                n += 1;
            }
        }
    }
    try testing.expect(n > 200);
    for (routine444_words) |w| try testing.expect(ruleBundle(w));
    inline for (.{ words1708, words1715, words1719, words1722, words1730 }) |run| {
        for (run) |w| try testing.expect(ruleBundle(w));
    }
}

/// Whether some wordsEq list of src starts with the literal: a test of the first word inside its rule.
fn namedWhole(src: []const u8, lit: []const u8) bool {
    var at: usize = 0;
    while (std.mem.indexOfPos(u8, src, at, lit)) |i| : (at = i + 1) {
        if (std.mem.endsWith(u8, src[0..i], "&.{ ") or std.mem.endsWith(u8, src[0..i], "&.{")) return true;
    }
    return false;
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
