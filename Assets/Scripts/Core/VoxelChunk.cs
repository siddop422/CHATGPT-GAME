using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace Blockbound
{
    [RequireComponent(typeof(MeshFilter),typeof(MeshRenderer),typeof(MeshCollider))]
    public sealed class VoxelChunk : MonoBehaviour
    {
        private const int Halo=1;
        private byte[,,] blocks;
        private VoxelWorld world;
        private MeshFilter solidFilter;
        private MeshCollider solidCollider;
        private MeshFilter waterFilter;
        private MeshRenderer waterRenderer;
        private VoxelWaterAnimator waterAnimator;
        private static readonly Vector3[][] Faces={
            new[]{new Vector3(0,1,0),new Vector3(0,1,1),new Vector3(1,1,1),new Vector3(1,1,0)},
            new[]{new Vector3(0,0,0),new Vector3(1,0,0),new Vector3(1,0,1),new Vector3(0,0,1)},
            new[]{new Vector3(0,0,0),new Vector3(0,1,0),new Vector3(1,1,0),new Vector3(1,0,0)},
            new[]{new Vector3(0,0,1),new Vector3(1,0,1),new Vector3(1,1,1),new Vector3(0,1,1)},
            new[]{new Vector3(0,0,0),new Vector3(0,0,1),new Vector3(0,1,1),new Vector3(0,1,0)},
            new[]{new Vector3(1,0,0),new Vector3(1,1,0),new Vector3(1,1,1),new Vector3(1,0,1)}
        };
        private static readonly Vector3Int[] Directions={
            new Vector3Int(0,1,0),new Vector3Int(0,-1,0),new Vector3Int(0,0,-1),
            new Vector3Int(0,0,1),new Vector3Int(-1,0,0),new Vector3Int(1,0,0)
        };
        public int ChunkX {get;private set;}
        public int ChunkZ {get;private set;}

        public void Initialize(VoxelWorld owner,int cx,int cz)
        {
            world=owner; ChunkX=cx; ChunkZ=cz;
            transform.position=new Vector3(cx*VoxelWorld.ChunkSize,0,cz*VoxelWorld.ChunkSize);
            solidFilter=GetComponent<MeshFilter>(); solidCollider=GetComponent<MeshCollider>();
            GetComponent<MeshRenderer>().sharedMaterial=world.SolidMaterial;
            GameObject water=new GameObject("Animated Water");
            water.transform.SetParent(transform,false);
            waterFilter=water.AddComponent<MeshFilter>();
            waterRenderer=water.AddComponent<MeshRenderer>();
            waterRenderer.sharedMaterial=world.WaterMaterial;
            waterAnimator=water.AddComponent<VoxelWaterAnimator>();
            Rebuild();
        }
        public BlockType GetLocalBlock(int wx,int wy,int wz)
        {
            if(blocks==null)return world.SampleBaseBlock(wx,wy,wz);
            int x=wx-ChunkX*VoxelWorld.ChunkSize+Halo;
            int z=wz-ChunkZ*VoxelWorld.ChunkSize+Halo;
            int y=wy+Halo;
            if(x<0||x>=blocks.GetLength(0)||z<0||z>=blocks.GetLength(2)||y<0||y>=blocks.GetLength(1))return BlockType.Air;
            return (BlockType)blocks[x,y,z];
        }
        public void Rebuild()
        {
            int s=VoxelWorld.ChunkSize,h=VoxelWorld.WorldHeight;
            blocks=new byte[s+2,h+2,s+2];
            for(int x=0;x<s+2;x++)for(int z=0;z<s+2;z++)
            {
                int wx=ChunkX*s+x-Halo,wz=ChunkZ*s+z-Halo;
                int surface=world.GetSurfaceHeight(wx,wz);
                bool beach=surface<=VoxelWorld.SeaLevel+2;
                for(int y=0;y<h+2;y++)
                {
                    int wy=y-Halo; BlockType block=BlockType.Air;
                    if(wy<=0)block=BlockType.Stone;
                    else if(wy<=surface)
                    {
                        if(world.IsCave(wx,wy,wz,surface))block=BlockType.Air;
                        else if(wy==surface)block=beach?BlockType.Sand:BlockType.Grass;
                        else if(wy>=surface-3)block=beach?BlockType.Sand:BlockType.Dirt;
                        else block=BlockType.Stone;
                    }
                    else if(wy<=VoxelWorld.SeaLevel&&surface<VoxelWorld.SeaLevel)block=BlockType.Water;
                    blocks[x,y,z]=(byte)block;
                }
            }
            AddTrees(); ApplyEdits(); BuildMeshes();
        }
        private void AddTrees()
        {
            int s=VoxelWorld.ChunkSize;
            for(int wx=ChunkX*s-3;wx<=(ChunkX+1)*s+2;wx++)
            for(int wz=ChunkZ*s-3;wz<=(ChunkZ+1)*s+2;wz++)
            {
                if(!world.IsTreePosition(wx,wz))continue;
                int ground=world.GetSurfaceHeight(wx,wz);
                if(ground<=VoxelWorld.SeaLevel+1||ground+6>=VoxelWorld.WorldHeight)continue;
                int trunk=4+world.TreeVariation(wx,wz)%2;
                for(int y=ground+1;y<=ground+trunk;y++)SetHalo(wx,y,wz,BlockType.Log);
                int crown=ground+trunk;
                for(int dy=-1;dy<=2;dy++)
                {
                    int radius=dy==2?1:2;
                    for(int dx=-radius;dx<=radius;dx++)for(int dz=-radius;dz<=radius;dz++)
                    {
                        if(Mathf.Abs(dx)+Mathf.Abs(dz)>radius+1)continue;
                        int lx=wx-ChunkX*s+Halo+dx,lz=wz-ChunkZ*s+Halo+dz,ly=crown+dy+Halo;
                        if(Inside(lx,ly,lz)&&blocks[lx,ly,lz]==(byte)BlockType.Air)blocks[lx,ly,lz]=(byte)BlockType.Leaves;
                    }
                }
            }
        }
        private void SetHalo(int wx,int wy,int wz,BlockType t)
        {
            int x=wx-ChunkX*VoxelWorld.ChunkSize+Halo,y=wy+Halo,z=wz-ChunkZ*VoxelWorld.ChunkSize+Halo;
            if(Inside(x,y,z))blocks[x,y,z]=(byte)t;
        }
        private bool Inside(int x,int y,int z)
        {
            return x>=0&&x<blocks.GetLength(0)&&y>=0&&y<blocks.GetLength(1)&&z>=0&&z<blocks.GetLength(2);
        }
        private void ApplyEdits()
        {
            foreach(KeyValuePair<Vector3Int,BlockType> e in world.Edits)
            {
                Vector3Int p=e.Key;
                int x=p.x-ChunkX*VoxelWorld.ChunkSize+Halo,y=p.y+Halo,z=p.z-ChunkZ*VoxelWorld.ChunkSize+Halo;
                if(Inside(x,y,z))blocks[x,y,z]=(byte)e.Value;
            }
        }
        private void BuildMeshes()
        {
            List<Vector3> verts=new List<Vector3>(12000);
            List<Vector2> uv=new List<Vector2>(12000);
            List<int> tris=new List<int>(18000);
            List<Vector3> waterVerts=new List<Vector3>(1200);
            List<Vector2> waterUv=new List<Vector2>(1200);
            List<int> waterTris=new List<int>(1800);
            for(int x=1;x<=VoxelWorld.ChunkSize;x++)
            for(int y=1;y<=VoxelWorld.WorldHeight;y++)
            for(int z=1;z<=VoxelWorld.ChunkSize;z++)
            {
                BlockType block=(BlockType)blocks[x,y,z];
                if(block==BlockType.Air)continue;
                int bx=x-Halo,by=y-Halo,bz=z-Halo;
                if(block==BlockType.Water)
                {
                    if((BlockType)blocks[x,y+1,z]!=BlockType.Water)AddWaterTop(bx,by,bz,waterVerts,waterUv,waterTris);
                    continue;
                }
                for(int face=0;face<6;face++)
                {
                    Vector3Int d=Directions[face];
                    BlockType neighbour=(BlockType)blocks[x+d.x,y+d.y,z+d.z];
                    if(BlockInfo.IsSolid(neighbour))continue;
                    AddFace(bx,by,bz,block,face,verts,uv,tris);
                }
            }
            Mesh solid=CreateMesh("Voxel terrain",verts,uv,tris);
            if(solidFilter.sharedMesh!=null)Destroy(solidFilter.sharedMesh);
            solidFilter.sharedMesh=solid;
            solidCollider.sharedMesh=null;
            solidCollider.sharedMesh=solid;
            Mesh water=CreateMesh("Water surface",waterVerts,waterUv,waterTris);
            if(waterFilter.sharedMesh!=null)Destroy(waterFilter.sharedMesh);
            waterFilter.sharedMesh=water;
            waterAnimator.SetMesh(water);
            waterRenderer.enabled=waterTris.Count>0;
        }
        private Mesh CreateMesh(string n,List<Vector3> v,List<Vector2> uv,List<int> t)
        {
            Mesh m=new Mesh();m.name=n;m.indexFormat=IndexFormat.UInt32;
            m.SetVertices(v);m.SetUVs(0,uv);m.SetTriangles(t,0);m.RecalculateNormals();m.RecalculateBounds();return m;
        }
        private void AddFace(int x,int y,int z,BlockType block,int face,List<Vector3> v,List<Vector2> uv,List<int> t)
        {
            int start=v.Count;Vector3[] f=Faces[face];
            for(int i=0;i<4;i++)v.Add(new Vector3(x,y,z)+f[i]);
            AddUvs(BlockInfo.AtlasTile(block,face),uv);
            t.Add(start);t.Add(start+1);t.Add(start+2);t.Add(start);t.Add(start+2);t.Add(start+3);
        }
        private void AddUvs(int tile,List<Vector2> uv)
        {
            const float inset=0.002f;
            float u=tile%4/4f+inset,v=tile/4/4f+inset,step=0.25f-inset*2f;
            uv.Add(new Vector2(u,v));uv.Add(new Vector2(u,v+step));uv.Add(new Vector2(u+step,v+step));uv.Add(new Vector2(u+step,v));
        }
        private void AddWaterTop(int x,int y,int z,List<Vector3> v,List<Vector2> uv,List<int> t)
        {
            int start=v.Count;float top=y+1.015f;
            v.Add(new Vector3(x,top,z));v.Add(new Vector3(x,top,z+1));v.Add(new Vector3(x+1,top,z+1));v.Add(new Vector3(x+1,top,z));
            uv.Add(new Vector2(0,0));uv.Add(new Vector2(0,1));uv.Add(new Vector2(1,1));uv.Add(new Vector2(1,0));
            t.Add(start);t.Add(start+1);t.Add(start+2);t.Add(start);t.Add(start+2);t.Add(start+3);
        }
        private void OnDestroy()
        {
            if(solidFilter!=null&&solidFilter.sharedMesh!=null)Destroy(solidFilter.sharedMesh);
            if(waterFilter!=null&&waterFilter.sharedMesh!=null)Destroy(waterFilter.sharedMesh);
        }
    }
}
