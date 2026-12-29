Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $m=New-Object Drawing.Bitmap $b.Width,$b.Height
[Drawing.Graphics]::FromImage($m).CopyFromScreen(0,0,0,0,$m.Size); $k=New-Object Drawing.Bitmap $m,([int]($b.Width*0.7)),([int]($b.Height*0.7)); $k.Save($args[0],[Drawing.Imaging.ImageFormat]::Jpeg)
