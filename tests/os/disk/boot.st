"Boot without any image module: the image comes from the disk written by os/mkimage --disk."
Eval [ Transcript showCr: 'booted: ', (Fs exists: '/boot/st-os.img') printString ]
