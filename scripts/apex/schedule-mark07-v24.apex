// Optional. Execute once per linked user. The scheduled job archives only.
System.schedule('MARK07 archive '+UserInfo.getUserId(),'0 15 2 * * ?',new M07Storage());
