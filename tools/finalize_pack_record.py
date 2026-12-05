from pathlib import Path
p=Path('docs/port-worklog.md')
s=p.read_text('utf-8').replace('已独立加载菜单，无运行错误，SHA256 文件已更新。','已独立加载菜单，并从资源包通过 16 项出击／再部署流程检查，无运行错误，SHA256 文件已更新。')
p.write_text(s,encoding='utf-8')