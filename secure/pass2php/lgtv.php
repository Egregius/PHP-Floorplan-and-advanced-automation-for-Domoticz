<?php
if ($status=='On') {
	if ($d['bose101']->m==1&&$d['boseliving']->s=='On'&&$d['bose101']->s=='On'&&$d['bose102']->s=='Off'&&$d['bose103']->s=='Off'&&$d['bose104']->s=='Off'&&$d['bose105']->s=='Off'&&$d['bose106']->s=='Off'&&$d['bose107']->s=='Off'&&$d['eettafel']->s==0) {
		bosekey("POWER", 0, 101, basename(__FILE__).':'.__LINE__);
		storesm('bose101', 'Off', 0, basename(__FILE__).':'.__LINE__);
		sw('boseliving', 'Off', basename(__FILE__).':'.__LINE__);
	}
	setNextubeMode();
} elseif ($status=='Off'&&$d['weg']->s==0) {
	$am=strtotime('7:00');
	$pm=strtotime('19:00');
	if($d['boseliving']->s=='Off'&&$time>=$am&&$time<$pm&&past('boseliving') > 60 ) sw('boseliving', 'On', basename(__FILE__).':'.__LINE__);
	elseif($d['dag']->s<0) sl('zithoek',15,basename(__FILE__).':'.__LINE__);
	setNextubeMode();
}
