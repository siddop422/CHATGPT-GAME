using UnityEngine;

namespace Blockbound
{
    [RequireComponent(typeof(CharacterController))]
    public sealed class VoxelPlayer : MonoBehaviour
    {
        public float MoveSpeed=5.2f, JumpHeight=1.25f, MouseSensitivity=2.1f, Reach=5.5f;
        private CharacterController controller;
        private Camera cam;
        private VoxelWorld world;
        private float verticalVelocity,pitch;
        private Vector2 mobileMove,mobileLook,leftStart;
        private int leftFinger=-1,rightFinger=-1;
        private bool jumpQueued,craftOpen;
        private readonly BlockType[] hotbar={BlockType.Dirt,BlockType.Stone,BlockType.Sand,BlockType.Log,BlockType.Leaves,BlockType.Planks,BlockType.CraftingTable,BlockType.WoodPickaxe};
        private readonly int[] inventory=new int[(int)BlockType.Count];
        public int SelectedSlot {get;private set;}
        public bool CraftOpen {get{return craftOpen;}}
        public Camera PlayerCamera {get{return cam;}}
        public BlockType SelectedItem {get{return hotbar[SelectedSlot];}}
        public int GetCount(BlockType item){return inventory[(int)item];}
        public BlockType GetHotbarItem(int slot){return hotbar[Mathf.Clamp(slot,0,7)];}

        private void Awake()
        {
            controller=GetComponent<CharacterController>();
            controller.height=1.8f;controller.radius=0.34f;controller.center=new Vector3(0,0.9f,0);controller.stepOffset=0.35f;controller.slopeLimit=48f;
            world=FindObjectOfType<VoxelWorld>();
            cam=GetComponentInChildren<Camera>();
            if(cam==null)
            {
                GameObject go=new GameObject("Player Camera");go.transform.SetParent(transform,false);go.transform.localPosition=new Vector3(0,1.62f,0);
                cam=go.AddComponent<Camera>();go.AddComponent<AudioListener>();
            }
            cam.fieldOfView=75f;cam.nearClipPlane=0.05f;cam.farClipPlane=150f;
            inventory[(int)BlockType.Dirt]=24;inventory[(int)BlockType.Stone]=20;inventory[(int)BlockType.Log]=8;
            inventory[(int)BlockType.Sand]=8;inventory[(int)BlockType.Planks]=4;
            Cursor.lockState=CursorLockMode.Locked;Cursor.visible=false;
        }
        private void Start()
        {
            if(world==null)world=FindObjectOfType<VoxelWorld>();
            if(world!=null)world.AttachPlayer(transform);
            gameObject.AddComponent<VoxelHUD>().Initialize(this);
        }
        private void Update()
        {
            if(world==null)world=FindObjectOfType<VoxelWorld>();
            HandleCursor();HandleInput();Move();
            if(!craftOpen){if(Input.GetMouseButtonDown(0))MineBlock();if(Input.GetMouseButtonDown(1))PlaceBlock();}
            float wheel=Input.mouseScrollDelta.y;
            if(Mathf.Abs(wheel)>0.01f)SelectedSlot=(SelectedSlot+(wheel>0?7:1))%8;
            for(int i=0;i<8;i++)if(Input.GetKeyDown((KeyCode)((int)KeyCode.Alpha1+i)))SelectedSlot=i;
        }
        private void HandleCursor()
        {
            if(Input.GetKeyDown(KeyCode.Escape)){craftOpen=false;Cursor.lockState=CursorLockMode.None;Cursor.visible=true;}
            if(Input.GetMouseButtonDown(0)&&Cursor.lockState!=CursorLockMode.Locked&&!Application.isMobilePlatform){Cursor.lockState=CursorLockMode.Locked;Cursor.visible=false;}
        }
        private void HandleInput()
        {
            mobileMove=Vector2.zero;mobileLook=Vector2.zero;
            if(Application.isMobilePlatform||Input.touchCount>0)
            {
                for(int i=0;i<Input.touchCount;i++)
                {
                    Touch t=Input.GetTouch(i);
                    if(t.phase==TouchPhase.Began)
                    {
                        if(t.position.x<Screen.width*0.46f&&leftFinger==-1){leftFinger=t.fingerId;leftStart=t.position;}
                        else if(t.position.x>=Screen.width*0.46f&&rightFinger==-1)rightFinger=t.fingerId;
                    }
                    if(t.fingerId==leftFinger)
                    {
                        mobileMove=Vector2.ClampMagnitude((t.position-leftStart)/72f,1f);
                        if(t.phase==TouchPhase.Ended||t.phase==TouchPhase.Canceled)leftFinger=-1;
                    }
                    if(t.fingerId==rightFinger)
                    {
                        if(t.phase==TouchPhase.Moved)mobileLook=t.deltaPosition*0.11f;
                        if(t.phase==TouchPhase.Ended||t.phase==TouchPhase.Canceled)rightFinger=-1;
                    }
                }
            }
            if(!craftOpen&&Cursor.lockState==CursorLockMode.Locked&&!Application.isMobilePlatform)
            {
                transform.Rotate(Vector3.up*Input.GetAxis("Mouse X")*MouseSensitivity);
                pitch=Mathf.Clamp(pitch-Input.GetAxis("Mouse Y")*MouseSensitivity,-83f,83f);
                cam.transform.localRotation=Quaternion.Euler(pitch,0,0);
            }
            else if(!craftOpen&&Application.isMobilePlatform)
            {
                transform.Rotate(Vector3.up*mobileLook.x*0.55f);
                pitch=Mathf.Clamp(pitch-mobileLook.y*0.55f,-83f,83f);cam.transform.localRotation=Quaternion.Euler(pitch,0,0);
            }
            if(Input.GetKeyDown(KeyCode.E)||Input.GetKeyDown(KeyCode.Tab))ToggleCrafting();
            if(Input.GetKeyDown(KeyCode.Space))jumpQueued=true;
        }
        private void Move()
        {
            if(controller==null||craftOpen)return;
            Vector2 input=Application.isMobilePlatform?mobileMove:new Vector2(Input.GetAxisRaw("Horizontal"),Input.GetAxisRaw("Vertical"));
            input=Vector2.ClampMagnitude(input,1f);
            Vector3 movement=transform.right*input.x+transform.forward*input.y;
            if(controller.isGrounded&&verticalVelocity<0)verticalVelocity=-2f;
            if(jumpQueued&&controller.isGrounded)verticalVelocity=Mathf.Sqrt(JumpHeight*2f*19.62f);
            jumpQueued=false;verticalVelocity-=19.62f*Time.deltaTime;
            controller.Move((movement*MoveSpeed+Vector3.up*verticalVelocity)*Time.deltaTime);
        }
        public void QueueJump(){jumpQueued=true;}
        public void SelectSlot(int slot){SelectedSlot=Mathf.Clamp(slot,0,7);}
        public void ToggleCrafting()
        {
            craftOpen=!craftOpen;
            if(craftOpen){Cursor.lockState=CursorLockMode.None;Cursor.visible=true;}
            else if(!Application.isMobilePlatform){Cursor.lockState=CursorLockMode.Locked;Cursor.visible=false;}
        }
        public void CloseCrafting()
        {
            craftOpen=false;
            if(!Application.isMobilePlatform){Cursor.lockState=CursorLockMode.Locked;Cursor.visible=false;}
        }
        public bool Craft(int recipe)
        {
            switch(recipe)
            {
                case 0:if(inventory[(int)BlockType.Log]<1)return false;inventory[(int)BlockType.Log]--;inventory[(int)BlockType.Planks]+=4;return true;
                case 1:if(inventory[(int)BlockType.Planks]<2)return false;inventory[(int)BlockType.Planks]-=2;inventory[(int)BlockType.Stick]+=4;return true;
                case 2:if(inventory[(int)BlockType.Planks]<4)return false;inventory[(int)BlockType.Planks]-=4;inventory[(int)BlockType.CraftingTable]++;return true;
                case 3:if(inventory[(int)BlockType.Planks]<3||inventory[(int)BlockType.Stick]<2)return false;inventory[(int)BlockType.Planks]-=3;inventory[(int)BlockType.Stick]-=2;inventory[(int)BlockType.WoodPickaxe]++;return true;
                default:return false;
            }
        }
        private bool Aim(out RaycastHit hit){return Physics.Raycast(cam.transform.position,cam.transform.forward,out hit,Reach,~0,QueryTriggerInteraction.Ignore);}
        public void MineBlock()
        {
            if(world==null)return;RaycastHit hit;if(!Aim(out hit))return;
            Vector3Int p=Vector3Int.FloorToInt(hit.point-hit.normal*0.025f);
            BlockType block=world.GetBlockAtWorld(p.x,p.y,p.z);
            if(block==BlockType.Air||block==BlockType.Water)return;
            BlockType drop=BlockInfo.DropFor(block);
            if(BlockInfo.IsPlaceable(drop))inventory[(int)drop]++;else inventory[(int)BlockType.Stone]++;
            world.SetBlock(p.x,p.y,p.z,BlockType.Air);
        }
        public void PlaceBlock()
        {
            if(world==null)return;BlockType type=SelectedItem;
            if(!BlockInfo.IsPlaceable(type)||inventory[(int)type]<=0)return;
            RaycastHit hit;if(!Aim(out hit))return;
            Vector3Int p=Vector3Int.FloorToInt(hit.point+hit.normal*0.025f);
            if(Vector3.Distance(transform.position,new Vector3(p.x+0.5f,p.y+0.5f,p.z+0.5f))<1.2f)return;
            if(world.GetBlockAtWorld(p.x,p.y,p.z)!=BlockType.Air)return;
            if(world.SetBlock(p.x,p.y,p.z,type))inventory[(int)type]--;
        }
    }
}
