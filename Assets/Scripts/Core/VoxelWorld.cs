using System.Collections.Generic;
using UnityEngine;

namespace Blockbound
{
    public sealed class VoxelWorld : MonoBehaviour
    {
        public const int ChunkSize=16, WorldHeight=48, SeaLevel=22;
        private const int Seed=481516;
        [Header("World settings")]
        [Range(1,6)] public int DesktopRenderDistance=3;
        [Range(1,4)] public int MobileRenderDistance=2;
        [Range(1,4)] public int ChunksBuiltPerFrame=2;

        private readonly Dictionary<Vector2Int,VoxelChunk> chunks=new Dictionary<Vector2Int,VoxelChunk>();
        private readonly Dictionary<Vector3Int,BlockType> edits=new Dictionary<Vector3Int,BlockType>();
        private readonly Queue<Vector2Int> queue=new Queue<Vector2Int>();
        private readonly HashSet<Vector2Int> queued=new HashSet<Vector2Int>();
        private Transform player;
        private Vector2Int lastCenter=new Vector2Int(int.MinValue,int.MinValue);
        private Texture2D atlas;
        public Material SolidMaterial {get;private set;}
        public Material WaterMaterial {get;private set;}
        public IDictionary<Vector3Int,BlockType> Edits {get{return edits;}}
        public int ActiveRenderDistance {get{return Application.isMobilePlatform?MobileRenderDistance:DesktopRenderDistance;}}

        private void Awake()
        {
            Application.targetFrameRate=60;
            QualitySettings.vSyncCount=0;
            QualitySettings.shadowDistance=48f;
            CreateMaterials();
        }
        private void Start()
        {
            if(player==null) { VoxelPlayer p=FindObjectOfType<VoxelPlayer>(); if(p!=null) AttachPlayer(p.transform); }
            if(player!=null) { Vector2Int c=WorldToChunk(player.position); CreateChunk(c.x,c.y); QueueChunks(c); }
        }
        public void AttachPlayer(Transform t)
        {
            player=t;
            if(player!=null) player.position=new Vector3(0.5f,GetSurfaceHeight(0,0)+3.2f,0.5f);
        }
        private void Update()
        {
            if(player==null)return;
            Vector2Int center=WorldToChunk(player.position);
            if(center!=lastCenter) QueueChunks(center);
            int built=0;
            while(queue.Count>0 && built<Mathf.Max(1,ChunksBuiltPerFrame))
            {
                Vector2Int c=queue.Dequeue(); queued.Remove(c);
                if(!chunks.ContainsKey(c) && Mathf.Abs(c.x-center.x)<=ActiveRenderDistance && Mathf.Abs(c.y-center.y)<=ActiveRenderDistance)
                { CreateChunk(c.x,c.y); built++; }
            }
            UnloadDistant(center);
        }
        private void QueueChunks(Vector2Int center)
        {
            lastCenter=center;
            List<Vector2Int> candidates=new List<Vector2Int>();
            int r=ActiveRenderDistance;
            for(int x=-r;x<=r;x++) for(int z=-r;z<=r;z++)
            {
                Vector2Int c=new Vector2Int(center.x+x,center.y+z);
                if(!chunks.ContainsKey(c)&&!queued.Contains(c)) candidates.Add(c);
            }
            candidates.Sort((a,b)=>(Mathf.Abs(a.x-center.x)+Mathf.Abs(a.y-center.y)).CompareTo(Mathf.Abs(b.x-center.x)+Mathf.Abs(b.y-center.y)));
            for(int i=0;i<candidates.Count;i++){queue.Enqueue(candidates[i]);queued.Add(candidates[i]);}
        }
        private void CreateChunk(int x,int z)
        {
            Vector2Int key=new Vector2Int(x,z);
            if(chunks.ContainsKey(key))return;
            GameObject go=new GameObject("Chunk "+x+", "+z);
            go.transform.SetParent(transform,false);
            VoxelChunk chunk=go.AddComponent<VoxelChunk>();
            chunks.Add(key,chunk);
            chunk.Initialize(this,x,z);
        }
        private void UnloadDistant(Vector2Int center)
        {
            int r=ActiveRenderDistance+1;
            List<Vector2Int> remove=null;
            foreach(KeyValuePair<Vector2Int,VoxelChunk> e in chunks)
                if(Mathf.Abs(e.Key.x-center.x)>r||Mathf.Abs(e.Key.y-center.y)>r){if(remove==null)remove=new List<Vector2Int>();remove.Add(e.Key);}
            if(remove==null)return;
            for(int i=0;i<remove.Count;i++){VoxelChunk c=chunks[remove[i]];chunks.Remove(remove[i]);if(c!=null)Destroy(c.gameObject);}
        }
        public BlockType GetBlockAtWorld(int x,int y,int z)
        {
            Vector3Int p=new Vector3Int(x,y,z); BlockType b;
            if(edits.TryGetValue(p,out b))return b;
            VoxelChunk c;
            if(chunks.TryGetValue(WorldToChunk(new Vector3(x,0,z)),out c))return c.GetLocalBlock(x,y,z);
            return SampleNaturalBlock(x,y,z);
        }
        public bool SetBlock(int x,int y,int z,BlockType type)
        {
            if(y<=0||y>=WorldHeight)return false;
            Vector3Int p=new Vector3Int(x,y,z);
            if(type==SampleNaturalBlock(x,y,z))edits.Remove(p);else edits[p]=type;
            Vector2Int coord=WorldToChunk(new Vector3(x,0,z));
            VoxelChunk c;
            if(chunks.TryGetValue(coord,out c))c.Rebuild();
            int lx=x-coord.x*ChunkSize, lz=z-coord.y*ChunkSize;
            if(lx==0||lx==ChunkSize-1||lz==0||lz==ChunkSize-1)
            {
                Vector2Int[] neighbours={new Vector2Int(coord.x-1,coord.y),new Vector2Int(coord.x+1,coord.y),new Vector2Int(coord.x,coord.y-1),new Vector2Int(coord.x,coord.y+1)};
                for(int i=0;i<neighbours.Length;i++)if(chunks.TryGetValue(neighbours[i],out c))c.Rebuild();
            }
            return true;
        }
        public int GetSurfaceHeight(int x,int z)
        {
            float broad=Mathf.PerlinNoise((x+Seed)*0.0065f,(z-Seed)*0.0065f);
            float detail=Mathf.PerlinNoise((x-Seed)*0.022f,(z+Seed)*0.022f);
            float ridge=1f-Mathf.Abs(Mathf.PerlinNoise((x+9301)*0.012f,(z-1831)*0.012f)*2f-1f);
            return Mathf.Clamp(Mathf.RoundToInt(10f+broad*20f+detail*7f+ridge*4f),6,WorldHeight-8);
        }
        public bool IsCave(int x,int y,int z,int surface)
        {
            if(y<5||y>surface-4)return false;
            float a=Mathf.PerlinNoise((x+Seed)*0.052f+y*0.019f,(z-Seed)*0.052f-y*0.016f);
            float b=Mathf.PerlinNoise((x-300)*0.091f,(z+y*2+100)*0.087f);
            return a>0.66f&&b>0.54f;
        }
        public bool IsTreePosition(int x,int z){return Hash(x,z)%10000u<145u;}
        public int TreeVariation(int x,int z){return (int)(Hash(x+17,z-29)%2u);}
        private uint Hash(int x,int z)
        {
            unchecked { uint h=(uint)(x*374761393+z*668265263+Seed*1442695041); h=(h^(h>>13))*1274126177u; return h^(h>>16); }
        }
        public BlockType SampleBaseBlock(int x,int y,int z)
        {
            BlockType b; if(edits.TryGetValue(new Vector3Int(x,y,z),out b))return b;
            return SampleNaturalBlock(x,y,z);
        }
        private BlockType SampleNaturalBlock(int x,int y,int z)
        {
            if(y<=0)return BlockType.Stone;
            if(y>=WorldHeight)return BlockType.Air;
            int h=GetSurfaceHeight(x,z);
            if(y<=h)
            {
                if(IsCave(x,y,z,h))return BlockType.Air;
                if(y==h)return h<=SeaLevel+2?BlockType.Sand:BlockType.Grass;
                if(y>=h-3)return h<=SeaLevel+2?BlockType.Sand:BlockType.Dirt;
                return BlockType.Stone;
            }
            return y<=SeaLevel&&h<SeaLevel?BlockType.Water:BlockType.Air;
        }
        private static Vector2Int WorldToChunk(Vector3 p){return new Vector2Int(Mathf.FloorToInt(p.x/ChunkSize),Mathf.FloorToInt(p.z/ChunkSize));}

        private void CreateMaterials()
        {
            atlas=BuildAtlas();
            Shader shader=Shader.Find("Standard");
            if(shader==null)shader=Shader.Find("Universal Render Pipeline/Lit");
            SolidMaterial=new Material(shader); SolidMaterial.name="Generated Pixel Terrain"; SolidMaterial.mainTexture=atlas; SolidMaterial.mainTexture.filterMode=FilterMode.Point; SolidMaterial.SetFloat("_Glossiness",0f);
            WaterMaterial=new Material(Shader.Find("Standard")); WaterMaterial.name="Soft Blue Water"; WaterMaterial.color=new Color(0.32f,0.66f,0.94f,0.63f);
            WaterMaterial.SetFloat("_Mode",3f); WaterMaterial.SetInt("_SrcBlend",(int)UnityEngine.Rendering.BlendMode.SrcAlpha);
            WaterMaterial.SetInt("_DstBlend",(int)UnityEngine.Rendering.BlendMode.OneMinusSrcAlpha); WaterMaterial.SetInt("_ZWrite",0);
            WaterMaterial.DisableKeyword("_ALPHATEST_ON"); WaterMaterial.EnableKeyword("_ALPHABLEND_ON"); WaterMaterial.DisableKeyword("_ALPHAPREMULTIPLY_ON"); WaterMaterial.renderQueue=3000;
        }
        private Texture2D BuildAtlas()
        {
            const int s=16; Texture2D tex=new Texture2D(64,64,TextureFormat.RGBA32,false);
            tex.filterMode=FilterMode.Point; tex.wrapMode=TextureWrapMode.Clamp;
            Color32[][] p={
                new[]{new Color32(73,155,61,255),new Color32(85,174,67,255),new Color32(61,137,53,255)},
                new[]{new Color32(111,77,48,255),new Color32(126,86,51,255),new Color32(91,63,40,255)},
                new[]{new Color32(115,78,49,255),new Color32(130,91,59,255),new Color32(100,66,43,255)},
                new[]{new Color32(118,121,126,255),new Color32(139,142,147,255),new Color32(98,102,108,255)},
                new[]{new Color32(214,195,133,255),new Color32(229,210,151,255),new Color32(193,172,112,255)},
                new[]{new Color32(111,75,42,255),new Color32(132,91,52,255),new Color32(91,59,35,255)},
                new[]{new Color32(48,122,50,255),new Color32(61,144,58,255),new Color32(37,104,45,255)},
                new[]{new Color32(164,112,64,255),new Color32(184,130,77,255),new Color32(143,93,51,255)},
                new[]{new Color32(173,116,60,255),new Color32(197,142,77,255),new Color32(143,91,47,255)},
                new[]{new Color32(83,133,59,255),new Color32(108,156,68,255),new Color32(58,105,49,255)},
                new[]{new Color32(171,124,79,255),new Color32(190,145,96,255),new Color32(133,91,56,255)},
                new[]{new Color32(125,82,48,255),new Color32(148,99,57,255),new Color32(105,68,43,255)},
                new[]{new Color32(93,151,198,255),new Color32(122,177,218,255),new Color32(70,128,180,255)},
                new[]{new Color32(95,95,105,255),new Color32(117,117,126,255),new Color32(76,76,86,255)},
                new[]{new Color32(100,145,71,255),new Color32(119,164,85,255),new Color32(78,122,63,255)},
                new[]{new Color32(70,70,78,255),new Color32(88,88,96,255),new Color32(55,55,62,255)}
            };
            System.Random rng=new System.Random(Seed);
            for(int tile=0;tile<16;tile++)
            {
                int ox=tile%4*s, oy=tile/4*s;
                for(int y=0;y<s;y++)for(int x=0;x<s;x++)
                {
                    Color32 c=p[tile][rng.Next(0,3)];
                    if(tile==1&&y>=4)c=p[2][rng.Next(0,3)];
                    if(tile==1&&y<4)c=p[0][rng.Next(0,3)];
                    if((tile==5||tile==10||tile==11)&&x%5==0)c=new Color32((byte)(c.r*0.72f),(byte)(c.g*0.72f),(byte)(c.b*0.72f),255);
                    if(tile==6&&rng.NextDouble()<0.12)c=new Color32(38,105,42,255);
                    tex.SetPixel(ox+x,oy+y,c);
                }
            }
            tex.Apply(false,false); return tex;
        }
        private void OnDestroy(){if(SolidMaterial!=null)Destroy(SolidMaterial);if(WaterMaterial!=null)Destroy(WaterMaterial);if(atlas!=null)Destroy(atlas);}
    }
}
