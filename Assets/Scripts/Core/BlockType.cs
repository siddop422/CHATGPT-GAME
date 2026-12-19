namespace Blockbound
{
    public enum BlockType : byte
    {
        Air=0, Grass=1, Dirt=2, Stone=3, Sand=4, Water=5, Log=6,
        Leaves=7, Planks=8, CraftingTable=9, Stick=10, WoodPickaxe=11, Count=12
    }

    public static class BlockInfo
    {
        public static bool IsSolid(BlockType t) => t != BlockType.Air && t != BlockType.Water && t != BlockType.Stick && t != BlockType.WoodPickaxe;
        public static bool IsPlaceable(BlockType t) => t == BlockType.Grass || t == BlockType.Dirt || t == BlockType.Stone ||
            t == BlockType.Sand || t == BlockType.Log || t == BlockType.Leaves || t == BlockType.Planks || t == BlockType.CraftingTable;
        public static BlockType DropFor(BlockType t) => t == BlockType.Grass ? BlockType.Dirt : t;
        public static string DisplayName(BlockType t)
        {
            switch(t) {
                case BlockType.Grass:return "Grass"; case BlockType.Dirt:return "Dirt"; case BlockType.Stone:return "Stone";
                case BlockType.Sand:return "Sand"; case BlockType.Log:return "Oak Log"; case BlockType.Leaves:return "Leaves";
                case BlockType.Planks:return "Planks"; case BlockType.CraftingTable:return "Crafting Table";
                case BlockType.Stick:return "Sticks"; case BlockType.WoodPickaxe:return "Wood Pickaxe"; default:return "Unknown";
            }
        }
        public static int AtlasTile(BlockType t,int face)
        {
            switch(t) {
                case BlockType.Grass:return face==0?0:(face==1?2:1);
                case BlockType.Dirt:return 2; case BlockType.Stone:return 3; case BlockType.Sand:return 4;
                case BlockType.Log:return face==0||face==1?10:5; case BlockType.Leaves:return 6;
                case BlockType.Planks:return 7; case BlockType.CraftingTable:return face==0?8:(face==1?2:11);
                default:return 3;
            }
        }
    }
}
