# pkgs/versions.nix шаблон sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
{
  amp-locker = {                                                        # обновляется иногда                                         !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ HTML !!!
    version = "1.6.2";                                                 # https://audioassault.mx/downloadAudioAssault
    url = "https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/AmpLockerLinux.zip";
    hash = "sha256-DgzZZ4X/3eWdPAHVEUvcm4H3J+zurZF0xgdPi3Lh18w=";
  };

  drum-locker = {                                                       # обновляется иногда                                         !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ HTML !!!
    version   = "1.0.3";                                                # https://audioassault.mx/downloadAudioAssault
    url       = "https://audioassaultdownloads.s3.amazonaws.com/AmpLocker/AmpLocker109/DrumLockerLinux.zip";
    hash      = "sha256-YPf3ZCVPP4qgVPdj0t5odSQLK1KhnwzrPuJIHF90tL0=";
  };

  lostSamplers = {                                                      # SuperflyDSP Lost Samplers – эмуляция шумов сэмплеров        !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ HTML !!!
    version    = "1.1.5";
    url        = "https://superflydsp.com/wp-content/uploads/2023/04/LostSamplers_1.1.5_Linux.zip";
    hash       = "sha256-dvHrEaDT9pLZMPPFv98/J2eAHSRWJS4F4d7a+gnVzoo=";
  };

  lostTapes = {                                                         # SuperflyDSP Lost Tapes – эмуляция магнитофона        !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ HTML !!!
    version = "1.0";
    url     = "https://superflydsp.com/wp-content/uploads/2022/05/LostTapes_Linux.zip";
    hash    = "sha256-c/LJcmJzS0cxB9uZTskfnkh/AM69qHmQh2wHum7yqbU=";
  };

  lostVinyls = {                                                        # SuperflyDSP Lost Vinyls – эмуляция винилового проигрывателя        !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ HTML !!!
    version  = "1.3.0";
    url      = "https://superflydsp.com/wp-content/uploads/2023/04/Lost-vinyls_v1.3.0_Linux.zip";
    hash     = "sha256-QT3WIh2wBiD6xnKINWvsV/jn7rA1GN/jj/B1OqFBwzs=";
  };

  mulhacen-clap = {                                                     # не обновляется автоматически (архив в своих GitHub Releases)
    version     = "0.15.0";                                             # https://node97.com/
    url         = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/personal-assets-1.0/Mulhacen-0.15.0.clap.xz";
    hash        = "sha256-/DOVCsGNXW3dsPiUXFkNY0MtlHhoildGGZVWOBcV4uA=";
    factoryUrl  = "https://github.com/Lucernov/Lucerno-PC_nixos-config/releases/download/personal-assets-1.0/Mulhacen-0.15.0-factory.tar.xz";
    factoryHash = "sha256-/0puIbYON4R1PX/TAu/B7BTws5pprNJWlL9RgeYVKso=";
  };

  mtpdk        = {                                                      # обновляется иногда                                         !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ API вендора !!!
    version = "2.1.5.3";                                             # https://www.powerdrumkit.com/linux.php
    url = "https://cdn1.resources.manda-audio.com/DOWNLOADS/products/mtpdk2_free/2.1.5/MTPDK-2.1.5.3-VST3-64bit-Linux-FULL.zip";
    hash = "sha256-0D8C2Yl/bchyE5Vx0XWZ9ZxP5U1H+tIXj5837xCyZFY=";
  };

  numa-player = {                                                       # обновляется иногда                                         !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ AUR !!!
    version = "2.2.5";                                                  # https://www.studiologic-music.com/products/numaplayer/
    url = "https://www.studiologic-music.com/api/get-files/NumaPlayer_2.2.5.deb";
    hash = "sha256-KpAFE7lFkhO0gZ6UKW1jqqnAC/mlJsk9uruEoqj9Yww=";
  };

  sforzando = {                                                         # обновляется иногда                                         !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ AUR с версионным URL !!!
    version = "1.982";                                                  # https://www.plogue.com/downloads.html
    url = "https://sforzando.s3.us-east-1.amazonaws.com/LINUX_plogue-sforzando_1.982_x86_64.zip";
    hash = "sha256-7ms1T9N1/50M4wgZaD9E07cSof5P9Tx35E3wNtqCqQA=";
  };

  tal-vocoder-2 = {                                                     # обновляется редко                                          !!! ОБНОВВЛЯЕТСЯ ЧЕРЗ AUR с вечным URL !!!
    version = "3.0.3";                                                  # https://tal-software.com/products/tal-vocoder
    url = "https://tal-software.com/downloads/plugins/TAL-Vocoder-2_64_linux.zip";
    hash = "sha256-vOSpQqN8DEK4f5vISeQnZBpxhW3AaW1+/0ImajeoPsY=";
  };
#------------------------------------------------------------------------------------------------------
#------------------------------------------------------------------------------------------------------
#------------------------------------------------------------------------------------------------------
  air-g-plugins = {                                                     # не обновляется (локальный репозиторий)
    version     = "1.0";
  };

  orchestools = {                                                       # не обновляется (локальный репозиторий)
    version   = "1.0";
  };

  ot-piano-s = {                                                        # не обновляется (локальный репозиторий)
    version  = "1.0";
  };

}
