p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\ImageTools.kt'
d = open(p, 'rb').read().decode('utf-8')
old = '''                        plan?.let { p ->
                            val (w, h) = p.targetSize(image.width, image.height)
                            Text(
                                "裁剪后 "${
                                    p.crop.rect(image.width, image.height).let {
                                        "${it.width}×${it.height}"
                                    }
                                } → 目标 $w × $h（缩放 ${p.scalePercent}%）",
                                fontSize = 11.sp, color = colors.primary
                            )
                        }'''
new = '''                        plan?.let { p ->
                            val (w, h) = p.targetSize(image.width, image.height)
                            val cropped = p.crop.rect(image.width, image.height)
                            val croppedText = cropped.width.toString() + "×" + cropped.height
                            Text(
                                "裁剪后 " + croppedText + " → 目标 " + w + " × " + h +
                                    "（缩放 " + p.scalePercent + "%）",
                                fontSize = 11.sp, color = colors.primary
                            )
                        }'''
assert old in d
d = d.replace(old, new)
open(p, 'wb').write(d.encode('utf-8'))
print('ok')
