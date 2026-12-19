using UnityEngine;

namespace Blockbound
{
    [RequireComponent(typeof(MeshFilter))]
    public sealed class VoxelWaterAnimator : MonoBehaviour
    {
        private Mesh mesh;
        private Vector3[] source;
        private Vector3[] output;
        public void SetMesh(Mesh value)
        {
            mesh=value;
            if(mesh==null)return;
            source=mesh.vertices;
            output=new Vector3[source.Length];
        }
        private void LateUpdate()
        {
            if(mesh==null||source==null)return;
            float t=Time.time*1.35f;
            for(int i=0;i<source.Length;i++)
            {
                Vector3 p=source[i];
                float wave=Mathf.Sin((p.x+transform.position.x)*0.42f+t)*0.045f;
                wave+=Mathf.Cos((p.z+transform.position.z)*0.36f-t*0.8f)*0.035f;
                output[i]=new Vector3(p.x,p.y+wave,p.z);
            }
            mesh.vertices=output;
            mesh.RecalculateNormals();
            mesh.RecalculateBounds();
        }
    }
}
