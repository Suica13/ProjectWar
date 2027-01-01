using Godot;
using System;

namespace ProjectWar.Fleet;

public partial class FleetArena
{
    private void AddStars()
    {
        var sky = new ColorRect { Color = new("040b15"), ZIndex = -20, MouseFilter=MouseFilterEnum.Ignore };
        AddChild(sky);
        sky.SetAnchorsAndOffsetsPreset(LayoutPreset.FullRect);
        sky.Draw += () =>
        {
            Vector2 view=sky.Size;
            for (int j=0;j<3;j++)
            {
                var cloud = view * new Vector2(.2f+j*.32f,.72f-.21f*j);
                for (int k=14;k>0;k--)
                    sky.DrawCircle(cloud,view.Y*.042f*k,new Color(.11f,.22f,.36f,.019f));
            }
            for (int i=0;i<_stars.Length;i++)
            {
                var p = _stars[i]*view;
                float bright = (i%13)/22f+.15f;
                sky.DrawRect(new Rect2(p,Vector2.One*(i%12==0?1.7f:1)),new Color(.74f,.85f,1,bright));
                if (i%93==0) sky.DrawCircle(p,3,new Color(.49f,.72f,1,.13f));
            }
            for(float x=20;x<view.X;x+=86) sky.DrawLine(new(x,0),new(x,view.Y),new Color(.31f,.66f,.85f,.063f));
            for(float y=20;y<view.Y;y+=86) sky.DrawLine(new(0,y),new(view.X,y),new Color(.31f,.66f,.85f,.063f));
        };
    }

    private void TextAt(string text,float x,float y,Color color,int size=15,float width=-1,HorizontalAlignment align=HorizontalAlignment.Left)
        => DrawString(Theme.DefaultFont,new(x,y),text,align,width,size,color);
    private void Centered(string text,float x,float y,float width,Color c,int size=15)
        => TextAt(text,x,y,c,size,width,HorizontalAlignment.Center);
    private void Border(Rect2 box,Color color,bool active=false)
    {
        DrawRect(box,active ? new Color("0b3548f2") : Panel);
        DrawRect(box,color,false,1);
    }
    private void Brackets(Vector2 p,float r, Color c)
    {
        for (int a=-1;a<=1;a+=2)
        for (int b=-1;b<=1;b+=2)
        {
            Vector2 corner = p + new Vector2(a,b)*r;
            DrawLine(corner,corner-new Vector2(8*a,0),c,2);
            DrawLine(corner,corner-new Vector2(0,8*b),c,2);
        }
    }

    private static readonly string[] Keys = {"Q","H","X","E","F","HOME","SPACE","R"};
    private static readonly string[] Titles = {"追加航点","停航","自主索敌","出击","定位本舰","全景","暂停","重新开始"};
    private void Orders()
    {
        ref readonly var player = ref _frame.Units[0];
        if (player.Hp<=0) return;
        Vector2 pos=Screen(player.Position);
        float radius = Math.Max(24,170*_zoom);
        Brackets(pos,radius,Blue);
        Centered("01   本舰",pos.X-65,pos.Y+radius+19,130,Blue,13);
        if (_frame.Orders[0] is { } waypoint)
        {
            Vector2 goal=Screen(waypoint);
            if (goal.DistanceTo(pos)>12)
            {
                DrawDashedLine(pos,goal,Blue,1.4f,7);
                DrawArc(goal,10,0,Mathf.Tau,30,Blue,2);
                DrawCircle(goal,2,Blue);
            }
            for (int j=0;j<_frame.Pending[0];j++)
            {
                Vector2 next=Screen(_frame.Waypoints[j]);
                DrawDashedLine(goal,next,new Color(Blue,.7f),1.3f,6);
                DrawCircle(next,10,Panel);
                DrawArc(next,10,0,Mathf.Tau,24,Blue,1.4f);
                Centered((j+2).ToString(),next.X-12,next.Y+4,24,Blue,12);
                goal=next;
            }
        }
        int target=_frame.Focus[0];
        if (target<0 || _frame.Units[target].Hp<=0) return;
        Vector2 enemy=Screen(_frame.Units[target].Position);
        Brackets(enemy,Math.Max(15,_frame.Units[target].Design<2 ? radius:32*_zoom),Red);
        DrawDashedLine(pos,enemy,new Color(Red,.52f),1.2f,6);
        Centered("优先目标",enemy.X-55,enemy.Y-16-radius,110,Red,14);
    }

    public override void _Draw()
    {
        float w=Size.X,h=Size.Y;
        if (!_loaded || _runner==null)
        {
            Centered("正在准备舰船与武装…",0,h*.5f,w,Blue,18);
            return;
        }
        int ally=0, enemy=0;
        for(int i=0;i<4;i++)
        {
            ally+=Captain ? (_frame.Units[_frame.Flagships[i]].Hp>0 ? 1:0) : _frame.Strength[i];
            enemy+=Captain ? (_frame.Units[_frame.Flagships[i+4]].Hp>0 ? 1:0) : _frame.Strength[i+4];
        }
        if(Captain) Orders();
        DrawRect(new Rect2(0,0,w,64),Panel);
        DrawLine(new(0,64),new(w,64),Line);
        TextAt(Captain?"单舰指挥":"舰队压力测试",20,30,White,21);
        TextAt(Captain?"ORBITAL   /   04 × 04":"ORBITAL   /   "+Population,21,51,Blue,12);
        float c=w*.5f;
        int seconds=_frame.Tick/60;
        Centered($"{seconds/60:00}:{seconds%60:00}",c-60,31,120,White,21);
        Centered(_runner.Paused?"已暂停":Captain?"轨道遭遇战":"持续交战",c-70,51,140,Dim,12);
        Centered((Captain?"友舰   ":"友军   ")+$"{ally:00}",c-200,37,125,Blue,19);
        Centered($"{enemy:00}"+(Captain?"   敌舰":"   敌军"),c+75,37,125,Red,19);
        DrawLine(new(c-185,48),new(c-90,48),Blue,2);
        DrawLine(new(c+90,48),new(c+185,48),Red,2);
        TextAt($"{Engine.GetFramesPerSecond():0} FPS     {_frame.Hz:0.0} Hz",w-260,28,White,16,240,HorizontalAlignment.Right);
        TextAt($"模拟 {_frame.AverageMs:F2} ms    在途 {_frame.Count}    入镜 {_batches.Visible}",w-320,49,Dim,13,300,HorizontalAlignment.Right);

        if (Captain)
        {
            Border(SidePanel,Line);
            TextAt("01    飞马级",29,108,White,18);
            float hp = _frame.Units[0].Hp;
            TextAt($"{hp:N0}  /  {_designs[0].Health:N0}",29,132,Blue,13);
            DrawRect(new Rect2(29,142,154,5),Line);
            DrawRect(new Rect2(29,142,154*hp/_designs[0].Health,5),Blue);
            TextAt("机库",29,175,Dim,14);
            TextAt($"剩余 {_frame.Reserve[0]} 架",80,175,White,14,103,HorizontalAlignment.Right);
            TextAt("火控",29,201,Dim,14);
            TextAt(_frame.Focus[0]<0?"自主索敌":"集中火力",80,201,_frame.Focus[0]<0?White:Red,14,103,HorizontalAlignment.Right);
            DrawLine(new(29,214),new(183,214),Line);
            int active=0, aligned=0, ready=0;
            var weapons=_designs[0].Guns;
            for (int j=0;j<weapons.Length;j++)
            {
                ref readonly var gun=ref _frame.Guns[j];
                bool working=hp>0 && gun.Damage<1;
                bool tracking=working && gun.Target>=0;
                bool loaded=working && gun.Ready<=_frame.Tick*FleetBattle.Dt;
                if (working) active++;
                if (tracking) aligned++;
                if (loaded) ready++;
                float step=154f/weapons.Length;
                Color status = !working ? Red : loaded ? Blue : tracking ? Gold : Line;
                DrawRect(new Rect2(29+step*j,251,step-1,8),status);
            }
            TextAt("可用炮位",29,239,Dim,14);
            TextAt($"{active} / {weapons.Length}",105,239,active<weapons.Length?Red:White,14,78,HorizontalAlignment.Right);
            TextAt($"跟踪 {aligned}    就绪 {ready}",29,280,Dim,13);
            DrawLine(new(29,292),new(183,292),Line);
            int focus=_frame.Focus[0];
            if (focus>=0 && _frame.Units[focus].Hp>0)
            {
                ref readonly var victim=ref _frame.Units[focus];
                float ratio=victim.Hp/_designs[victim.Design].Health;
                string name=victim.Design switch { 1=>"契贝级", 3=>"扎古Ⅱ", _=>"战斗机" };
                TextAt(name,29,315,Red,14);
                TextAt($"{ratio:P0}",103,315,Red,14,80,HorizontalAlignment.Right);
            }
            else TextAt("未指定目标",29,315,Dim,14);
            string nav = hp<=0 ? "本舰已沉没" :
                _frame.Orders[0] is { } end && (end-_frame.Units[0].Position).LengthSquared()>100 ? "驶向航点" : "保持位置";
            TextAt(nav,29,342,hp<=0?Red:Blue);
        }
        else
        {
            Border(SidePanel,Line);
            TextAt("模拟统计",29,108,White,17);
            TextAt($"发射  {_frame.Fired:N0}",29,132,Blue);
            TextAt($"命中  {_frame.Hits:N0}",29,154,White);
            TextAt($"耐久重置  {_frame.Lost:N0}",29,176,Gold);
            TextAt($"盾牌抵挡  {_frame.Blocks:N0}",29,198,White);
            TextAt($"溅射命中  {_frame.Splash:N0}",29,220,White);
            TextAt($"炮位损毁  {_frame.Disabled:N0}",29,242,Red);
        }
        DrawRect(new Rect2(0,h-100,w,100),Panel);
        DrawLine(new(0,h-100),new(w,h-100),Line);
        string tip = Captain ? "点空域设航点    ·    Shift 追加航点    ·    点敌方设目标    ·    拖动平移    ·    滚轮或双指缩放" :
            "自动交战     ·     击毁后立即恢复耐久     ·     拖动平移     ·     滚轮缩放";
        Centered(_notice>0?_message:tip,0,h-76,w,_notice>0?Gold:Dim,14);
        for(int i=Captain ? 0 : 5;i<8;i++)
        {
            Rect2 box = ButtonBox(i);
            bool inactive = (i<4 && (_frame.Units[0].Hp<=0 || (i==3 && _frame.Reserve[0]==0))) ||
                (_frame.Result!=Outcome.Fighting && (i<4 || i==6));
            bool on = !inactive && ((i==0 && _append) || (i==3 && _frame.Launching[0]) || (i==6 && _runner.Paused));
            bool hover = !inactive && box.HasPoint(GetLocalMousePosition());
            Border(box, on || hover ? Blue : Line, on || hover);
            string title = i switch { 3 => _frame.Reserve[0]==0?"机库已空":on?"暂停出击":"舰载机出击", 6 when on=>"继续", _=>Titles[i] };
            Centered(title,box.Position.X,h-41,box.Size.X,inactive?Dim:White,15);
            Centered(Keys[i],box.Position.X,h-25,box.Size.X,on?Gold:Blue,11);
        }
        if (_runner.Paused) Centered("战斗暂停",0,h*.44f,w,Gold,26);
        if (_frame.Result!=Outcome.Fighting)
        {
            Color cEnd = _frame.Result==Outcome.Defeat ? Red : Blue;
            Border(new Rect2(w*.5f-190,h*.5f-56,380,112),cEnd);
            string result = _frame.Result switch { Outcome.Victory=>"敌舰全灭  ·  胜利", Outcome.Defeat=>"友舰全灭  ·  败北", _=>"双方全灭  ·  平局" };
            Centered(result,0,h*.5f-6,w,cEnd,24);
            Centered("按 R 或点击重新开始",0,h*.5f+28,w,White,15);
        }
    }
}
