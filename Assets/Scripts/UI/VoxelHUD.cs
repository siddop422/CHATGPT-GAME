using UnityEngine;

namespace Blockbound
{
    public sealed class VoxelHUD : MonoBehaviour
    {
        private VoxelPlayer player;
        private GUIStyle panel,title,text,selected,slot,button;
        private bool ready;
        public void Initialize(VoxelPlayer owner){player=owner;}
        private Texture2D Texture(Color c){Texture2D t=new Texture2D(1,1);t.SetPixel(0,0,c);t.Apply();return t;}
        private void EnsureStyles()
        {
            if(ready)return;
            panel=new GUIStyle(GUI.skin.box);panel.normal.background=Texture(new Color(0.035f,0.055f,0.07f,0.93f));panel.padding=new RectOffset(14,14,12,12);
            title=new GUIStyle(GUI.skin.label);title.fontSize=Mathf.Clamp(Screen.width/55,18,30);title.fontStyle=FontStyle.Bold;title.normal.textColor=new Color(0.75f,0.93f,0.69f);
            text=new GUIStyle(GUI.skin.label);text.fontSize=Mathf.Clamp(Screen.width/95,12,18);text.normal.textColor=Color.white;
            selected=new GUIStyle(GUI.skin.button);selected.fontSize=14;selected.fontStyle=FontStyle.Bold;selected.normal.background=Texture(new Color(0.29f,0.55f,0.29f,0.98f));selected.normal.textColor=Color.white;
            slot=new GUIStyle(GUI.skin.button);slot.fontSize=12;slot.wordWrap=true;slot.normal.textColor=Color.white;
            button=new GUIStyle(GUI.skin.button);button.fontSize=15;button.fontStyle=FontStyle.Bold;button.normal.textColor=Color.white;button.normal.background=Texture(new Color(0.12f,0.22f,0.17f,0.96f));
            ready=true;
        }
        private void OnGUI()
        {
            if(player==null)return;EnsureStyles();DrawCrosshair();DrawTop();DrawHotbar();DrawTouchButtons();
            if(player.CraftOpen)DrawCrafting();
        }
        private void DrawCrosshair()
        {
            if(player.CraftOpen)return;float x=Screen.width*0.5f,y=Screen.height*0.5f;
            GUI.color=new Color(1,1,1,0.88f);
            GUI.DrawTexture(new Rect(x-1,y-8,2,16),Texture2D.whiteTexture);
            GUI.DrawTexture(new Rect(x-8,y-1,16,2),Texture2D.whiteTexture);GUI.color=Color.white;
        }
        private void DrawTop()
        {
            GUI.Box(new Rect(14,14,340,68),GUIContent.none,panel);
            GUI.Label(new Rect(27,20,320,30),"BLOCKBOUND / INFINITE WORLDS",title);
            GUI.Label(new Rect(28,51,320,20),"WASD Move  •  Space Jump  •  E Craft  •  LMB Mine",text);
        }
        private void DrawHotbar()
        {
            int w=66,g=5,total=w*8+g*7,start=(Screen.width-total)/2,top=Screen.height-93;
            for(int i=0;i<8;i++)
            {
                BlockType item=player.GetHotbarItem(i);
                string label=(i+1)+"\\n"+ShortName(item)+"\\n"+player.GetCount(item);
                if(GUI.Button(new Rect(start+i*(w+g),top,w,66),label,i==player.SelectedSlot?selected:slot))player.SelectSlot(i);
            }
        }
        private string ShortName(BlockType item)
        {
            if(item==BlockType.CraftingTable)return "Table";if(item==BlockType.WoodPickaxe)return "Pickaxe";
            if(item==BlockType.Leaves)return "Leaves";return BlockInfo.DisplayName(item);
        }
        private void DrawTouchButtons()
        {
            if(!Application.isMobilePlatform)return;
            float w=90,h=58,right=Screen.width-16,bottom=Screen.height-170;
            if(GUI.Button(new Rect(right-w,bottom,w,h),"MINE",button))player.MineBlock();
            if(GUI.Button(new Rect(right-w,bottom+h+8,w,h),"PLACE",button))player.PlaceBlock();
            if(GUI.Button(new Rect(right-w*2-10,bottom+h+8,w,h),"JUMP",button))player.QueueJump();
            if(GUI.Button(new Rect(right-w*2-10,bottom,w,h),"CRAFT",button))player.ToggleCrafting();
            GUI.Label(new Rect(20,Screen.height-110,170,30),"Drag left to move",text);
        }
        private void DrawCrafting()
        {
            float w=Mathf.Min(540,Screen.width-30),h=390;Rect r=new Rect((Screen.width-w)*0.5f,(Screen.height-h)*0.5f,w,h);
            GUI.Box(r,GUIContent.none,panel);GUI.Label(new Rect(r.x+20,r.y+18,w-40,36),"CRAFTING",title);
            GUI.Label(new Rect(r.x+20,r.y+58,w-40,24),"Logs "+player.GetCount(BlockType.Log)+"   Planks "+player.GetCount(BlockType.Planks)+"   Sticks "+player.GetCount(BlockType.Stick),text);
            CraftButton(new Rect(r.x+20,r.y+100,w-40,48),"4x Planks  •  1 Oak Log",0);
            CraftButton(new Rect(r.x+20,r.y+156,w-40,48),"4x Sticks  •  2 Planks",1);
            CraftButton(new Rect(r.x+20,r.y+212,w-40,48),"Crafting Table  •  4 Planks",2);
            CraftButton(new Rect(r.x+20,r.y+268,w-40,48),"Wood Pickaxe  •  3 Planks + 2 Sticks",3);
            if(GUI.Button(new Rect(r.x+20,r.y+330,w-40,42),"CLOSE (E)",button))player.CloseCrafting();
        }
        private void CraftButton(Rect r,string label,int recipe){if(GUI.Button(r,label,button))player.Craft(recipe);}
    }
}
