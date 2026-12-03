// SPDX-License-Identifier: GPL-3.0-or-later
// Windows HID transport for the PowerShell QuadCast controller.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace QuadCastControl {
 public sealed class Device : IDisposable {
  [StructLayout(LayoutKind.Sequential)] struct InterfaceData { public int Size; public Guid Class; public int Flags; public IntPtr Reserved; }
  [StructLayout(LayoutKind.Sequential)] struct OverlappedData { public IntPtr Internal, InternalHigh; public uint Offset, OffsetHigh; public IntPtr Event; }
  [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid guid);
  [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr data);
  [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr data);
  [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr data, IntPtr caps);
  [DllImport("hid.dll")] static extern bool HidD_FlushQueue(SafeFileHandle h);
  [DllImport("setupapi.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, string e, IntPtr p, uint f);
  [DllImport("setupapi.dll", SetLastError=true)] static extern bool SetupDiEnumDeviceInterfaces(IntPtr set, IntPtr info, ref Guid g, uint index, ref InterfaceData data);
  [DllImport("setupapi.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr set, ref InterfaceData data, IntPtr detail, uint size, out uint required, IntPtr info);
  [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern SafeFileHandle CreateFile(string p, uint a, uint s, IntPtr sec, uint disposition, uint flags, IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadFile(SafeFileHandle h, IntPtr b, uint n, out uint count, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool WriteFile(SafeFileHandle h, IntPtr b, uint n, out uint count, IntPtr ov);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetOverlappedResult(SafeFileHandle h, IntPtr ov, out uint count, bool wait);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool CancelIoEx(SafeFileHandle h, IntPtr ov);
  [DllImport("kernel32.dll")] static extern IntPtr CreateEvent(IntPtr sec, bool manual, bool initial, string name);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint timeout);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  SafeFileHandle handle;
  public string Path { get; private set; }
  public int InputLength { get; private set; }
  public int OutputLength { get; private set; }
  public static Device Open() {
   List<string> diagnostics=new List<string>();
   Guid g; HidD_GetHidGuid(out g);
   IntPtr set=SetupDiGetClassDevs(ref g,null,IntPtr.Zero,18);
   if(set==new IntPtr(-1)) throw new Win32Exception();
   try {
    for(uint i=0;;i++) {
     InterfaceData data=new InterfaceData(); data.Size=Marshal.SizeOf(typeof(InterfaceData));
     if(!SetupDiEnumDeviceInterfaces(set,IntPtr.Zero,ref g,i,ref data)) {
      int error=Marshal.GetLastWin32Error(); if(error==259) break; throw new Win32Exception(error);
     }
     uint required;
     SetupDiGetDeviceInterfaceDetail(set,ref data,IntPtr.Zero,0,out required,IntPtr.Zero);
     IntPtr detail=Marshal.AllocHGlobal((int)required);
     try {
      Marshal.WriteInt32(detail,IntPtr.Size==8?8:6);
      if(!SetupDiGetDeviceInterfaceDetail(set,ref data,detail,required,out required,IntPtr.Zero)) continue;
      string path=Marshal.PtrToStringUni(IntPtr.Add(detail,4));
      if(path.IndexOf("vid_03f0&pid_02b5&mi_01",StringComparison.OrdinalIgnoreCase)<0) continue;
      SafeFileHandle h=CreateFile(path,0,3,IntPtr.Zero,3,0,IntPtr.Zero);
      if(h.IsInvalid) { diagnostics.Add("Interface access error "+Marshal.GetLastWin32Error()); h.Dispose(); continue; }
      int input=0, output=0; bool match=false;
      using(h) {
       IntPtr prep;
       if(HidD_GetPreparsedData(h,out prep)) {
        IntPtr caps=Marshal.AllocHGlobal(64);
        try {
         if(HidP_GetCaps(prep,caps)==0x110000) {
          match=(ushort)Marshal.ReadInt16(caps,0)==0xFF00 && (ushort)Marshal.ReadInt16(caps,2)==0xFF13;
          input=(ushort)Marshal.ReadInt16(caps,4); output=(ushort)Marshal.ReadInt16(caps,6);
          diagnostics.Add("Usage="+((ushort)Marshal.ReadInt16(caps,0)).ToString("X4")+", page="+((ushort)Marshal.ReadInt16(caps,2)).ToString("X4")+", input="+input+", output="+output);
         }
        } finally { Marshal.FreeHGlobal(caps); HidD_FreePreparsedData(prep); }
       }
      }
      if(!match) continue;
      if(input<16 || output!=64) throw new InvalidOperationException("Unexpected HID report sizes. No lighting commands were sent.");
      h=CreateFile(path,0xC0000000,3,IntPtr.Zero,3,0x40000000,IntPtr.Zero);
      if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error,"Cannot open the RGB controller. Close other RGB software and retry."); }
      return new Device {handle=h, Path=path, InputLength=input, OutputLength=output};
     } finally { Marshal.FreeHGlobal(detail); }
    }
   } finally { SetupDiDestroyDeviceInfoList(set); }
   throw new InvalidOperationException("QuadCast 2 S RGB controller not found. Connect the microphone and click Detect. "+String.Join("; ",diagnostics.ToArray()));
  }
  byte[] Transfer(byte[] bytes, bool read) {
   int size=read?InputLength:OutputLength;
   IntPtr buffer=Marshal.AllocHGlobal(size), ov=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(OverlappedData)));
   IntPtr ev=CreateEvent(IntPtr.Zero,true,false,null);
   try {
    if(ev==IntPtr.Zero) throw new Win32Exception();
    Marshal.StructureToPtr(new OverlappedData { Event=ev },ov,false);
    if(!read) { if(bytes.Length!=size) throw new ArgumentException("Invalid packet size"); Marshal.Copy(bytes,0,buffer,size); }
    uint count;
    bool done=read?ReadFile(handle,buffer,(uint)size,out count,ov):WriteFile(handle,buffer,(uint)size,out count,ov);
    if(!done) {
     int error=Marshal.GetLastWin32Error(); if(error!=997) throw new Win32Exception(error);
     if(WaitForSingleObject(ev,600)!=0) {
      CancelIoEx(handle,ov); GetOverlappedResult(handle,ov,out count,true);
      throw new TimeoutException("RGB controller did not respond. Close NGENUITY / OpenRGB, then reconnect the microphone.");
     }
     if(!GetOverlappedResult(handle,ov,out count,false)) throw new Win32Exception();
    }
    if(!read && count!=size) throw new InvalidOperationException("Incomplete lighting command.");
    byte[] result=new byte[count]; if(read) Marshal.Copy(buffer,result,0,(int)count); return result;
   } finally { if(ev!=IntPtr.Zero) CloseHandle(ev); Marshal.FreeHGlobal(ov); Marshal.FreeHGlobal(buffer); }
  }
  public void Flush() { HidD_FlushQueue(handle); }
  public void Exchange(byte[] packet) {
   Transfer(packet,false);
   byte[] response=Transfer(null,true);
   if(response.Length<16 || response[14]!=packet[0] || response[15]!=packet[1])
    throw new InvalidOperationException("Unexpected controller response. Another RGB program may be active.");
  }
  public void Dispose() { if(handle!=null) {handle.Dispose(); handle=null;} }
 }
}
