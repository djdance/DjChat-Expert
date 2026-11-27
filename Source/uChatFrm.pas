unit uChatFrm;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, Vcl.Graphics, Vcl.Controls,
  Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, System.JSON, IOUtils, Vcl.ExtCtrls,
  System.UITypes, System.IniFiles,Vcl.WinXCtrls,Winapi.Messages,System.Generics.Collections,System.Generics.Defaults,
  System.Net.HttpClient, System.Net.URLClient, System.Net.Mime,
  System.StrUtils,System.DateUtils,
  Vcl.ComCtrls,  System.Math,
  //IdIOHandler,IdIOHandlerSocket, IdIOHandlerStack,
  System.Actions, Vcl.ActnList, Vcl.Buttons;

const
  cAttachBoundary = '--== Attached entire code file ==--';

type
  TUIState = (stReady, stLoadingModels, stBusy);
  TAIProvider = (apOllama, apOpenAICompatible);

  TChatForm = class(TForm)
    AskPanel: TPanel;
    btnSend: TButton;
    QuestionMemo: TMemo;
    Splitter1: TSplitter;
    Panel1: TPanel;
    AttachFileCheckBox: TCheckBox;
    Label1: TLabel;
    PasteButton: TButton;
    ClearChatButton: TButton;
    PrefsButton: TButton;
    ActivityIndicator1: TActivityIndicator;
    OptionsPanel: TPanel;
    TokenUsageProgressBar: TProgressBar;
    Label2: TLabel;
    OllamaTestButton: TButton;
    Label3: TLabel;
    SummaryMemo: TMemo;
    SummaryMemoShowButton: TButton;
    Panel2: TPanel;
    Label5: TLabel;
    OllamaSyspromptEdit: TEdit;
    Panel3: TPanel;
    WarnLabel: TLabel;
    ModelContextLimitEdit: TEdit;
    ActionList1: TActionList;
    Action1: TAction;
    Panel4: TPanel;
    ApiKeyEdit: TEdit;
    Button1: TButton;
    OllamaPingButton: TButton;
    StatusBar1: TStatusBar;
    Panel5: TPanel;
    ModelComboBox: TComboBox;
    ModelCommentEdit: TEdit;
    modelUrlEdit: TComboBox;
    AnswerRichEdit: TRichEdit;
    PrefsSpeedButton: TSpeedButton;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure QuestionMemoChange(Sender: TObject);
    procedure btnSendClick(Sender: TObject);
    procedure PasteButtonClick(Sender: TObject);
    procedure ClearChatButtonClick(Sender: TObject);
    procedure PrefsButtonClick(Sender: TObject);
    procedure OllamaTestButtonClick(Sender: TObject);
    procedure ModelComboBoxDropDown(Sender: TObject);
    procedure ModelComboBoxCloseUp(Sender: TObject);
    procedure SummaryMemoShowButtonClick(Sender: TObject);
    procedure QuestionMemoKeyPress(Sender: TObject; var Key: Char);
    procedure Action1Execute(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure Button1Click(Sender: TObject);
    procedure OllamaPingButtonClick(Sender: TObject);
    procedure AttachFileCheckBoxClick(Sender: TObject);
    procedure ModelCommentEditChange(Sender: TObject);
    procedure modelUrlEditChange(Sender: TObject);
    procedure ApiKeyEditExit(Sender: TObject);
    procedure ApiKeyEditEnter(Sender: TObject);
    procedure StatusBar1DrawPanel(StatusBar: TStatusBar; Panel: TStatusPanel;      const Rect: TRect);
    procedure FormResize(Sender: TObject);
  private
    FIsActivated: Boolean; // Флаг для первого запуска
    FHistory: TJSONArray;
    FApiKeys: TDictionary<string, string>;
    FActiveClient: THTTPClient;
    FActiveRequest: IHTTPRequest;
    FFileName: string;
    selectedText,selectedFile:string;
    mode:integer;
    FOldActivityIndicatorProc: TWndMethod;
    FModelContextLimit: Integer; // Хранит лимит контекста (в токенах) для текущей модели
    FRequestTimer: TTimer;
    FRequestStartTime: TDateTime;
    FModelStats: TDictionary<string, string>; // model -> 'date|comment|maxSec'
    FCurrentRequestStart: TDateTime;
    FUpdatingComment: Boolean;                // защита от рекурсии при программной установке
    FGigaToken: string;
    FGigaTokenExpires: TDateTime;
    procedure SetStatField(const Model, Field: string; const Value: string);
    procedure UpdateModelCommentFromStats;
    procedure FormatRichEdit(Rich: TRichEdit);
    procedure updateOllamaContextLimit;
    procedure processCallFromMenu;
    procedure ApplyApiKeyForCurrentUrl;
    procedure LoadHistoryFromFile;
    procedure SaveHistoryToFile;
    procedure SummarizeHistoryIfNeeded;
    //procedure getModelContextLimitIfNeed;
    procedure DisableUI(disable:TUIState = stBusy);
    procedure ActivityIndicatorWindowProc(var Message: TMessage);
    function GetPost2Ollama(const ABaseUrl: string; AJsonToSend: TJSONObject; const timeout: integer): TJSONObject;
    procedure ChatWithOllama(mode:String = 'default');
    procedure RequestTimerTimer(Sender: TObject);
    procedure GetGigaChatToken;
    procedure GetContextLimitFromModel;
    procedure PrintError(const ErrorMessage: string; isError:boolean=true);

  public
    procedure PrepareForUnload;
  end;

var
  ChatForm: TChatForm;

procedure ShowChatForm(const selectedText,selectedFile: string; mode:integer);

implementation

{$R *.dfm}

uses uMiniChatExpert;

procedure ShowChatForm(const selectedText,selectedFile: string; mode:integer);
begin
  var firstStart:=not Assigned(ChatForm);

  //test! if firstStart then ChatForm := TChatForm.Create(Application);
  if firstStart then ChatForm := TChatForm.Create(nil); //nil чтобы не падало при Uninstall

  ChatForm.selectedText:=selectedText;
  ChatForm.selectedFile:=selectedFile;
  ChatForm.mode:=mode;
  ChatForm.Show;
  TThread.CreateAnonymousThread(procedure begin
    if firstStart then begin
      //sleep(1500); //wait while form is ready
      var Waited:=0;
      while (Waited<50) and MiniChatExpert.IsIDEStillLoading do begin
        Sleep(100);
        Inc(Waited);
      end;
    end;
    TThread.Synchronize(nil,procedure begin
      ChatForm.processCallFromMenu;
    end);
  end).Start;
end;
procedure TChatForm.FormActivate(Sender: TObject);
begin
  // Если форма активируется первый раз (сразу после создания), пропускаем, так как данные уже переданы через ShowChatForm.
  if not FIsActivated then begin
    FIsActivated := True;
    Exit;
  end;
  // Вызываем функцию из uMiniChatExpert для получения актуальных данных
  MiniChatExpert.GetEditorSelection(selectedText, selectedFile);
  processCallFromMenu;
end;
procedure TChatForm.FormCreate(Sender: TObject);
var
  AppDataPath: string;
begin
  FIsActivated := False;
  FHistory := TJSONArray.Create;
  FModelStats := TDictionary<string, string>.Create;
  FApiKeys := TDictionary<string, string>.Create;

  FRequestTimer := TTimer.Create(Self);
  FRequestTimer.Interval := 1000; // Обновление каждую секунду
  FRequestTimer.Enabled := False;
  FRequestTimer.OnTimer := RequestTimerTimer;
  StatusBar1.Panels[0].Text := 'Ready';
  OptionsPanel.tag:=OptionsPanel.height;
  FGigaToken := '';
  FGigaTokenExpires := 0;

  {
  The default context length in Ollama is 4096 tokens. https://docs.ollama.com/context-length
  Tasks which require large context like web search, agents, and coding tools should be set to at least 32000 tokens.
  Change the slider in the Ollama app under settings to your desired context length.
  }
  FModelContextLimit := 4096;
  TokenUsageProgressBar.Max:=FModelContextLimit;

  // Формируем путь в AppData
  AppDataPath := TPath.Combine(TPath.GetHomePath, 'DjChatExpert');
  ForceDirectories(AppDataPath);
  FFileName := TPath.Combine(AppDataPath, 'config.json');
  SummaryMemo.Lines.Add('Settings in '+FFileName);
  modelUrlEdit.Items.Clear;
  modelUrlEdit.Items.Add('http://localhost:11434');
  modelUrlEdit.Items.Add('http://192.168.0.2:11434');
  modelUrlEdit.Items.Add('https://api.mistral.ai');
  modelUrlEdit.Items.Add('https://openrouter.ai');
  modelUrlEdit.Items.Add('https://api.giga.chat');
  modelUrlEdit.Items.Add('https://ai.api.cloud.yandex.net');

  // Перехватываем сообщения индикатора, чтобы работал клик==отмена
  FOldActivityIndicatorProc := ActivityIndicator1.WindowProc;
  ActivityIndicator1.WindowProc := ActivityIndicatorWindowProc;


  // Запускаем в отдельном потоке чтобы форма коректно спозиционировалась
  TThread.CreateAnonymousThread(procedure begin
    TThread.Synchronize(nil,procedure begin
      LoadHistoryFromFile;
    end);
  end).Start;

end;
procedure TChatForm.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FHistory);
  FreeAndNil(FApiKeys);
  FreeAndNil(FModelStats);
  ChatForm := nil;
end;
procedure TChatForm.FormResize(Sender: TObject);
begin
  StatusBar1.Panels[0].Width := width div 2;
  StatusBar1.Panels[1].Width := width div 2;
end;

procedure TChatForm.PrepareForUnload;
begin
  DisableUI(stReady);
  if Assigned(FActiveRequest) then FActiveRequest.Cancel;
  if Assigned(FActiveClient) then FreeAndNil(FActiveClient);
  FRequestTimer.Enabled := False;
  sleep(300);
end;
//быстрый вызов из Tools в поисках юнита.
procedure TChatForm.processCallFromMenu;
begin
  // если IDE ещё не готова — выходим тихо, не крешимся
  if not Assigned(MiniChatExpert) then Exit;
  if MiniChatExpert.IsIDEStillLoading then Exit;


  PasteButton.Enabled:=selectedText<>'';
  AttachFileCheckBox.Enabled:=selectedFile<>'';
  AttachFileCheckBox.Caption:='Entire file '+ExtractFileName(selectedFile);
  QuestionMemoChange(nil);
  if QuestionMemo.CanFocus then QuestionMemo.SetFocus;
  if mode=2 then begin
     QuestionMemo.text:= 'Programming in modern Delphi. Reply ONLY with the unit name that contains: '+sLineBreak + selectedText;
     btnSendClick(nil);
     QuestionMemo.text:='';
     mode:=0;
  end;
end;


//юзерское окно чата
procedure TChatForm.QuestionMemoChange(Sender: TObject);
begin
  btnSend.Enabled:=trim(QuestionMemo.Text)<>'';
end;
procedure TChatForm.QuestionMemoKeyPress(Sender: TObject; var Key: Char);
begin
  //it works! if Key = #10 then Key := #0;
end;
procedure TChatForm.Action1Execute(Sender: TObject);
begin
  TThread.CreateAnonymousThread(procedure begin Sleep(50);TThread.Synchronize(nil, procedure begin btnSend.Click; end); end).Start;
end;
procedure TChatForm.PasteButtonClick(Sender: TObject);
begin
  if selectedText='' then exit;
  QuestionMemo.Text:=QuestionMemo.Text+sLineBreak+sLineBreak+selectedText;
  //if AskPanel.Height<height div 2 then AskPanel.Height:=height div 2;
end;
procedure TChatForm.PrefsButtonClick(Sender: TObject);
begin
  //анимация появления
  OptionsPanel.enabled:=false;
  OptionsPanel.height:=ifthen(OptionsPanel.Visible, OptionsPanel.tag,0); //from
  var Target := ifthen(OptionsPanel.Visible, 0, OptionsPanel.tag); //to
  var Step := (Target-OptionsPanel.Height) div 4;
  OptionsPanel.Visible:=true;
  while OptionsPanel.Height <> Target do begin
    OptionsPanel.Height := OptionsPanel.Height + Step;
    if ((Step>0)and(OptionsPanel.Height>Target))or((Step<0)and(OptionsPanel.Height<Target)) then
      OptionsPanel.Height := Target;
    Sleep(30);
  end;
  //finally after animation
  OptionsPanel.Visible:=Target>0;
  OptionsPanel.enabled:=true;
  PrefsSpeedButton.flat:=OptionsPanel.Visible;
  if not OptionsPanel.Visible then SaveHistoryToFile
end;
procedure TChatForm.ClearChatButtonClick(Sender: TObject);
begin
  if MessageDlg('Clear chat history?', mtConfirmation, [mbYes, mbNo], 0) = mrYes then begin
    AnswerRichEdit.Lines.Clear;
    FreeAndNil(FHistory);
    FHistory := TJSONArray.Create;
    SaveHistoryToFile;
  end;
end;


function ParseStat(const S: string; out Date, Comment, MaxSec: string): Boolean;
var P1, P2: Integer;
begin
  Date := ''; Comment := ''; MaxSec := '';
  P1 := Pos('|', S);
  if P1 = 0 then Exit(False);
  P2 := PosEx('|', S, P1 + 1);
  if P2 = 0 then Exit(False);
  Date := Copy(S, 1, P1 - 1);
  Comment := Copy(S, P1 + 1, P2 - P1 - 1);
  MaxSec := Copy(S, P2 + 1, MaxInt);
  Result := True;
end;
function BuildStat(const Date, Comment, MaxSec: string): string;
begin
  Result := Date + '|' + Comment + '|' + MaxSec;
end;
function GetModelKey(const ComboText: string): string;
var  P: Integer;
begin
  P := Pos('--', ComboText);
  Result := Trim(if P>0 then Copy(ComboText, 1, P-1) else ComboText);
end;
function DetectProvider(const Url: string): TAIProvider;
begin
  var L := LowerCase(Url);
  if L.Contains('ollama') or L.Contains('localhost')
    or L.Contains('//192.168.') or L.Contains('//127.') or L.Contains('//0.0.')
    or L.Contains(':11434') or L.Contains('http://')
  then Exit(apOllama);
  Result := apOpenAICompatible;
end;
function NormalizeBaseUrl(const Url: string): string;
begin // Нормализация базового URL: убираем хвостовой слэш и /v1, если он есть
  Result := Url.TrimEnd(['/']);
  if Result.EndsWith('/v1') then Result := Result.Substring(0, Result.Length - 3);
end;
function UrlKey(const Url: string): string;
begin
  Result := LowerCase(NormalizeBaseUrl(Trim(Url)));
end;
function BuildChatEndpoint(const BaseUrl: string; Provider: TAIProvider): string;
begin  // Собрать chat/completions endpoint
  var  B := NormalizeBaseUrl(BaseUrl);
  if Provider = apOpenAICompatible then
    Result := B + '/v1/chat/completions'
  else
    Result := B + '/api/chat';
end;
function BuildModelsEndpoint(const BaseUrl: string; Provider: TAIProvider): string;
begin // Собрать /models endpoint для дропдауна/теста
  var  B := NormalizeBaseUrl(BaseUrl);
  if Provider = apOpenAICompatible then
    Result := B + '/v1/models'
  else
    Result := B + '/api/tags';
end;


//обращения по сети
procedure TChatForm.ActivityIndicatorWindowProc(var Message: TMessage);
begin
  if (Message.Msg = WM_LBUTTONUP) then begin
    //QuestionMemo.Text:=QuestionMemo.Text+sLineBreak+ 'TChatForm.ActivityIndicatorWindowProc, Assigned(FActiveHttp)='+booltostr(Assigned(FActiveHttp))+', FActiveHttp=nil='+booltostr(FActiveHttp=nil)+' '+datetimetostr(now);
    GetPost2Ollama('',nil,0);//break connection
  end;
  // вызываем старую процедуру, чтобы индикатор крутился
  if Assigned(FOldActivityIndicatorProc) then FOldActivityIndicatorProc(Message);
end;
procedure TChatForm.AttachFileCheckBoxClick(Sender: TObject);
var CurrText, CurrFile: string;
begin
  if not AttachFileCheckBox.Checked then begin
    PrintError('');
    Exit;
  end;
  var CurrChars := 0;
  var LastIdx := 0;
  for var I := FHistory.Count - 1 downto 0 do if TJSONObject(FHistory.Items[I]).GetValue('role').Value = 'system' then begin
    LastIdx := I; Break;
  end;
  for var I := LastIdx to FHistory.Count - 1 do begin
    var Item := TJSONObject(FHistory.Items[I]);
    if Item.TryGetValue('content', CurrText) then Inc(CurrChars, Length(CurrText));
    if Item.TryGetValue('file', CurrFile) and (CurrFile <> '') and FileExists(CurrFile) then Inc(CurrChars, TFile.GetSize(CurrFile));
  end;
  var FileChars := 0;
  if FileExists(selectedFile) then FileChars := TFile.GetSize(selectedFile);
  var TotalTokens:Int64 := (CurrChars + FileChars) div 4;
  if TotalTokens > FModelContextLimit then
    PrintError(Format('Warning: will attach ~%d tokens > limit %d', [TotalTokens, FModelContextLimit]))
  else
    PrintError('');
  StatusBar1.Invalidate;
end;
procedure TChatForm.OllamaPingButtonClick(Sender: TObject);
begin
  StatusBar1.Panels[0].Text := 'Pinging AI...';
  QuestionMemo.text:= 'This is just a test. Just answer YES if you received this.';
  var sysprompt:=OllamaSyspromptEdit.text; OllamaSyspromptEdit.text:='';
  btnSendClick(nil);
  TThread.CreateAnonymousThread(procedure begin
    sleep(100);
    TThread.Synchronize(nil, procedure begin
      QuestionMemo.text:='';
      OllamaSyspromptEdit.text:=sysprompt;
    end);
  end).Start;
end;
procedure TChatForm.OllamaTestButtonClick(Sender: TObject);  //test of connectivity
var
  JsonObj: TJSONObject;
  DummyValue: TJSONValue;
  ErrVal: TJSONValue;
  TestUrl: string;
  ErrMsg: string;
begin
  var Provider := DetectProvider(modelUrlEdit.Text);
  TestUrl := BuildModelsEndpoint(modelUrlEdit.Text, Provider);//+'/stub';
  StatusBar1.Panels[0].Text := 'Testing connection... ' + TestUrl;
  if SummaryMemo.Visible then SummaryMemo.Lines.Add('Testing connection... ' + TestUrl);
  JsonObj := GetPost2Ollama(TestUrl, nil, 1000);
  try
    if SummaryMemo.Visible then SummaryMemo.Lines.Add('Got '+JsonObj.ToString);
    var s:='Server is';
    if Assigned(JsonObj) then begin
      if false
        or JsonObj.TryGetValue('data', DummyValue) or JsonObj.TryGetValue('detail', DummyValue) //OpenRouter/OpenAI
        or JsonObj.TryGetValue('models', DummyValue) //Ollama
        or JsonObj.TryGetValue('message', DummyValue) //alive but weird/error/auth
      then
        s:=s+' OK'
      else
        s:=s+' alive';
      if JsonObj.TryGetValue('error', ErrVal) then
        s:=s+' but swears';
    end else s:=s+' failed';
    ShowMessage(s);
  finally
    if Assigned(JsonObj) then JsonObj.Free;
  end;
end;
procedure TChatForm.DisableUI(disable:TUIState = stBusy);
begin
  TThread.Synchronize(nil,procedure begin
    if ActivityIndicator1.Animate=(disable>stReady) then exit;//already was toggled
    ActivityIndicator1.Animate:=disable>stReady;
    QuestionMemo.ReadOnly:=disable>stReady;
    PrefsButton.Enabled:=disable=stReady;
    PrefsSpeedButton.Enabled:=disable=stReady;
    OllamaTestButton.Enabled:=disable=stReady;
    OllamaPingButton.Enabled:=disable=stReady;
    btnSend.Enabled:=disable=stReady;
    //also...
    ClearChatButton.Enabled:=disable=stReady;
    ModelComboBox.Enabled:=disable<stBusy; //чтобы не схлопывалось в момент открытия
    modelUrlEdit.Enabled:=disable=stReady;
    ModelCommentEdit.Enabled:=disable=stReady;
  end);
end;
procedure TChatForm.RequestTimerTimer(Sender: TObject);
var
  Secs: Integer;
begin
  Secs := SecondsBetween(Now, FRequestStartTime);
  if Secs < 60 then
    StatusBar1.Panels[0].Text := 'Waiting for response... ' + IntToStr(Secs) + 's'
  else
    StatusBar1.Panels[0].Text := 'Loading model... ' + IntToStr(Secs div 60) + 'm ' + IntToStr(Secs mod 60) + 's';
end;
procedure TChatForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if ActivityIndicator1.Animate then canclose:=false;
end;

//выбор модели
procedure TChatForm.ModelComboBoxCloseUp(Sender: TObject);
begin
  if (ModelComboBox.Text='') or string(ModelComboBox.Text).StartsWith('───') then  begin
    showmessage('"'+ModelComboBox.Text+'" not a model!');
    exit;
  end;
  TThread.ForceQueue(nil, procedure begin
    //SummaryMemo.Lines.add('ModelComboBoxCloseUp '+ModelComboBox.Text);//debug
    SetStatField(GetModelKey(ModelComboBox.Text), 'date', FormatDateTime('yyyy-mm-dd', Date));
    UpdateModelCommentFromStats;
    GetContextLimitFromModel;
    SaveHistoryToFile;
  end);
end;
procedure TChatForm.GetContextLimitFromModel;
var
  Provider: TAIProvider;
  ModelId, Url: string;
  JsonObj: TJSONObject;
  LimitVal: Integer;
begin
  ModelId := GetModelKey(ModelComboBox.Text);
  if ModelId.IsEmpty then Exit;
  Provider := DetectProvider(modelUrlEdit.Text);
  Url := NormalizeBaseUrl(modelUrlEdit.Text) + '/v1/models/' + ModelId;
  JsonObj := GetPost2Ollama(Url, nil, 5000);
  if not Assigned(JsonObj) then Exit;
  try
    // есть у OpenAI/OpenRouter/Mistral
    if JsonObj.TryGetValue<Integer>('max_context_length', LimitVal) then
    else if JsonObj.TryGetValue<Integer>('context_length', LimitVal) then
    else Exit; // поля нет — ничего не делаем
    // Обновляем UI и внутреннее состояние
    TThread.Synchronize(nil,procedure begin
      if ModelContextLimitEdit.Text<>LimitVal.ToString then begin
        ModelContextLimitEdit.Text := LimitVal.ToString;
        updateOllamaContextLimit;
        showmessage('Context limit auto changed');
      end;
    end);
  finally
    JsonObj.Free;
  end;
end;

function IsCodingModel(const Id: string): Boolean;
begin
  var  L := LowerCase(Id);
  Result := L.Contains('code')
         or L.StartsWith('devstral-')     // Mistral AI 2026: Devstral (агентный кодер)
         or L.StartsWith('magistral-')    // Mistral AI 2026: Magistral (reasoning, годится для кодинга)
         ;
end;
procedure TChatForm.ModelComboBoxDropDown(Sender: TObject);
      type TModelEntry = record
        Id: string;
        Display: string;
        IsCoding: Boolean;
        IsDeprecated: Boolean;
      end;
var
  JsonObj: TJSONObject;
  ModelsArr: TJSONArray;
  NameVal: TJSONValue;
  Provider: TAIProvider;
  ModelsUrl: string;
begin
  DisableUI(stLoadingModels);
  Provider := DetectProvider(modelUrlEdit.Text);
  ModelsUrl := BuildModelsEndpoint(modelUrlEdit.Text, Provider);
  JsonObj := GetPost2Ollama(ModelsUrl, nil, 5000);
  try
    if not Assigned(JsonObj) then Exit;
    var ErrVal: TJSONValue;
    if JsonObj.TryGetValue('error', ErrVal) or JsonObj.TryGetValue('detail', ErrVal) then begin
      // покажем ошибку в комбобоксе, чтобы юзер понял, что что-то не так
      ModelComboBox.Items.BeginUpdate;
      try
        ModelComboBox.Items.Clear;
        ModelComboBox.Items.Add('⚠ ' + ErrVal.ToString);
      finally
        ModelComboBox.Items.EndUpdate;
      end;
      Exit;
    end;

    // Ollama: "models"; OpenAI/Mistral: "data"
    ModelsArr := nil;
    if not JsonObj.TryGetValue<TJSONArray>('models', ModelsArr) then JsonObj.TryGetValue<TJSONArray>('data', ModelsArr);
    if not Assigned(ModelsArr) then Exit;

    ModelComboBox.Items.BeginUpdate;
    try
      ModelComboBox.Items.Clear;

      // Собираем пары (id, displayLine) в список, чтобы потом отсортировать
      var Entries: TArray<TModelEntry> := [];
      SetLength(Entries, ModelsArr.Count);
      var Count := 0;

      for var I := 0 to ModelsArr.Count - 1 do
      begin
        if not (ModelsArr.Items[I] is TJSONObject) then Continue;
        var MObj := ModelsArr.Items[I] as TJSONObject;
        var Id: string := '';
        if not MObj.TryGetValue('name', Id) then      // Ollama
          MObj.TryGetValue('id', Id);                 // OpenAI/Mistral
        if Id = '' then Continue;
        var AlreadyExists := False;
        for var K := 0 to Count - 1 do
          if Entries[K].Id = Id then          begin
            AlreadyExists := True;
            Break;
          end;
        if AlreadyExists then          Continue;

        var IsCoding := (Provider = apOpenAICompatible) and IsCodingModel(Id);
        var IsDeprecated := False;
        var DeprecationStr := '';
        if Provider = apOpenAICompatible then
        begin
          var Dep: TJSONValue;
          if MObj.TryGetValue('deprecation', Dep) and not (Dep is TJSONNull) then
          begin
            IsDeprecated := True;
            DeprecationStr := Dep.Value;
          end;
        end;

        // Собираем display-строку
        var Display := Id;
        if Provider = apOpenAICompatible then
        begin
          var HumanName := MObj.GetValue<string>('name', '');
          var Ctx := MObj.GetValue<Integer>('max_context_length', 0);
          var Aliases := MObj.GetValue<TJSONArray>('aliases',nil);
          var IsLatest := False;
          if Assigned(Aliases) then
            for var J := 0 to Aliases.Count - 1 do
              if LowerCase(Aliases.Items[J].Value).EndsWith('-latest') then begin
                IsLatest := True;
                Break;
              end;
          var Parts: TArray<string> := [];
          if (HumanName <> '') and (not SameText(HumanName, Id)) then Parts := Parts + [HumanName];
          if IsLatest then Parts := Parts + ['latest'];
          if Ctx > 0 then Parts := Parts + ['ctx ' + IntToStr(Ctx div 1000) + 'k'];
          if IsDeprecated then Parts := Parts + ['⚠ ' + DeprecationStr];

          if Length(Parts) > 1 then Display := Id + ' -- ' + string.Join(' · ', Parts);
        end        else        begin
          // Для Ollama — старый формат с comment/maxsec, оставляем как было
          var StatStr, D, C, M: string;
          D := ''; C := ''; M := '';
          if FModelStats.TryGetValue(Id, StatStr) then ParseStat(StatStr, D, C, M);
          if not (C.IsEmpty and M.IsEmpty) then Display := Id + ' -- ' + C + ' (answers in ' + M + 's, measured ' + D + ')';
        end;

        Entries[Count].Id := Id;
        Entries[Count].Display := Display;
        Entries[Count].IsCoding := IsCoding;
        Entries[Count].IsDeprecated := IsDeprecated;
        Inc(Count);
      end;
      SetLength(Entries, Count);

      // Сортировка: сначала кодинг (для OpenAI), потом не-deprecated, потом по id
      TArray.Sort<TModelEntry>(Entries, TComparer<TModelEntry>.Construct(
        function(const A, B: TModelEntry): Integer
        begin
          if A.IsCoding <> B.IsCoding then
            Exit(Ord(B.IsCoding) - Ord(A.IsCoding));  // кодинг выше
          if A.IsDeprecated <> B.IsDeprecated then
            Exit(Ord(A.IsDeprecated) - Ord(B.IsDeprecated)); // не-deprecated выше
          Result := CompareText(A.Id, B.Id);
        end));

      // Группируем: для OpenAI — разделители "— Coding —" и "— Other —"
      var LastGroup := -1;
      for var I := 0 to High(Entries) do
      begin
        var Group := ifthen(Entries[I].IsCoding, 0, 1);
        if (Provider = apOpenAICompatible) and (Group <> LastGroup) then
        begin
          if LastGroup <> -1 then
            ModelComboBox.Items.Add(''); // пустая строка-разделитель
          ModelComboBox.Items.Add('─── ' + ifthen(Group = 0, 'Coding', 'Other') + ' ───');
          LastGroup := Group;
        end;
        ModelComboBox.Items.Add(Entries[I].Display);
      end;
    finally
      ModelComboBox.Items.EndUpdate;
    end;
  finally
    JsonObj.Free;
  end;
end;


procedure TChatForm.SetStatField(const Model, Field: string; const Value: string);
var  S, D, C, M: string;
begin
  //SummaryMemo.Lines.add('SetStatField('+model+', '+field+', '+value+')');//debug
  if Model = '' then Exit;
  if not FModelStats.TryGetValue(Model, S) then S := BuildStat(FormatDateTime('yyyy-mm-dd', Date), '', '0');
  ParseStat(S, D, C, M);
  //SummaryMemo.Lines.add('SetStatField: ParseStat => '+D+','+C+','+M+')');//debug
  if SameText(Field, 'date') then D := Value
  else if SameText(Field, 'comment') then C := Value
  else if SameText(Field, 'maxsec') then M := Value;
  //SummaryMemo.Lines.add('SetStatField: save '+D+','+C+','+M+')');//debug
  FModelStats.AddOrSetValue(Model, BuildStat(D, C, M));
end;
procedure TChatForm.StatusBar1DrawPanel(StatusBar: TStatusBar;  Panel: TStatusPanel; const Rect: TRect);
begin
  if Panel.Index = 1 then  begin
    var IsExhausted := Panel.Text.StartsWith('⚠');
    if IsExhausted then    begin
      StatusBar.Canvas.Brush.Color := clRed;
      StatusBar.Canvas.Font.Color := clWhite;
    end    else    begin
      StatusBar.Canvas.Brush.Color := clBtnFace;
      StatusBar.Canvas.Font.Color := clWindowText;
    end;
    StatusBar.Canvas.FillRect(Rect);
    StatusBar.Canvas.TextRect(Rect, Rect.Left + 4, Rect.Top + 2, Panel.Text);
  end;
end;

procedure TChatForm.UpdateModelCommentFromStats;
var RealModel,S, D, C, M: string;
begin
  FUpdatingComment := True;
  try
    RealModel := GetModelKey(ModelComboBox.Text);
    if FModelStats.TryGetValue(RealModel, S) and ParseStat(S, D, C, M) then begin
      ModelCommentEdit.Text := C;
      //SummaryMemo.Lines.add('UpdateModelCommentFromStats: ModelCommentEdit:='+C);//debug
    end else begin
      ModelCommentEdit.Text := '';
      //SummaryMemo.Lines.add('UpdateModelCommentFromStats: ModelCommentEdit removed');//debug
    end;
  finally
    FUpdatingComment := False;
  end;
end;
procedure TChatForm.ModelCommentEditChange(Sender: TObject);
begin
  if FUpdatingComment then Exit;
  if ModelComboBox.Text = '' then Exit;
  SetStatField(GetModelKey(ModelComboBox.Text), 'comment', ModelCommentEdit.Text);
  SaveHistoryToFile;
end;






//конфиг и история
procedure TChatForm.ApplyApiKeyForCurrentUrl;
begin
  var K := '';
  FApiKeys.TryGetValue(UrlKey(modelUrlEdit.Text), K);
  ApiKeyEdit.Text := K;
  modelUrlEditChange(nil); //toggle entire key field visibility
end;
procedure TChatForm.modelUrlEditChange(Sender: TObject);
begin
  var NewUrl := UrlKey(modelUrlEdit.Text);
  var K := '';
  FApiKeys.TryGetValue(NewUrl, K);
  ApiKeyEdit.Text := K;
  ApiKeyEdit.Visible := DetectProvider(modelUrlEdit.Text) = apOpenAICompatible;
  ApiKeyEditExit(nil);   // apply pass mask to key field
  SaveHistoryToFile;//save prefs
end;
procedure TChatForm.ApiKeyEditEnter(Sender: TObject);
begin
  SendMessage(ApiKeyEdit.Handle, EM_SETPASSWORDCHAR, 0, 0); //clear password mask
end;
procedure TChatForm.ApiKeyEditExit(Sender: TObject);
begin
  if ApiKeyEdit.Text <> '' then //set password mask
    SendMessage(ApiKeyEdit.Handle, EM_SETPASSWORDCHAR, Ord('*'), 0)
  else
    SendMessage(ApiKeyEdit.Handle, EM_SETPASSWORDCHAR, 0, 0);
  if Sender<>nil then begin
    // сохраняем ключ для текущего URL
    var CurUrl := UrlKey(modelUrlEdit.Text);
    if CurUrl <> '' then
      if Trim(ApiKeyEdit.Text) <> '' then
        FApiKeys.AddOrSetValue(CurUrl, Trim(ApiKeyEdit.Text))
      else
        FApiKeys.Remove(CurUrl);
  end;
end;
procedure TChatForm.LoadHistoryFromFile;
var
  MainObj: TJSONObject;
  HistoryArr: TJSONArray;
  SettingsObj: TJSONObject;
  I: Integer;
  Item: TJSONValue;
  texxt: string;
  Role, Text, Filename: string;
begin
  if not FileExists(FFileName) then Exit;
  try
    MainObj := TJSONObject.ParseJSONValue(TFile.ReadAllText(FFileName, TEncoding.UTF8)) as TJSONObject;
    if not Assigned(MainObj) then Exit;
    try
      // 1. Загружаем Настройки
      if MainObj.TryGetValue<TJSONObject>('Settings', SettingsObj) then begin
        var L, T, W, H: Integer; // Загружаем все 4 параметра в временные переменные, чтобы не дергать форму
        if SettingsObj.TryGetValue('Left', L) and SettingsObj.TryGetValue('Top', T) then
          if SettingsObj.TryGetValue('Width', W) and SettingsObj.TryGetValue('Height', H) then SetBounds(L, T, W, H);
        if SettingsObj.TryGetValue('WindowState', I) then WindowState := TWindowState(I);
        if SettingsObj.TryGetValue('OllamaUrl', texxt) then modelUrlEdit.text:=texxt else modelUrlEdit.text:='http://localhost:11434';
        if SettingsObj.TryGetValue('OllamaModel', texxt) then ModelComboBox.Text := texxt;
        if SettingsObj.TryGetValue('OllamaContextLimit', texxt) then ModelContextLimitEdit.Text := texxt;
        if not SettingsObj.TryGetValue('OllamaSysprompt', texxt) then texxt:='You are a senior Delphi (Object Pascal) developer. Use ONLY Delphi syntax (VCL/FMX). Write modern efficient code: compact style, inline vars, ternary operators. One-liners preferred.';
        OllamaSyspromptEdit.text:= texxt;

        FApiKeys.Clear;
        var KeysObj: TJSONObject;
        if SettingsObj.TryGetValue<TJSONObject>('OllamaKeys', KeysObj) then
          for var Pair in KeysObj do FApiKeys.AddOrSetValue(Pair.JsonString.Value, Pair.JsonValue.Value);
        ApplyApiKeyForCurrentUrl;

        //статы
        var StatsObj := TJSONObject.Create;
        if SettingsObj.TryGetValue<TJSONObject>('ModelStats', StatsObj) then begin
          FModelStats.Clear;
          for var Pair in StatsObj do
            FModelStats.AddOrSetValue(Pair.JsonString.Value, Pair.JsonValue.Value);
        end;
      end;
      updateOllamaContextLimit;
      UpdateModelCommentFromStats;

      // 2. Загружаем Историю
      if MainObj.TryGetValue<TJSONArray>('Messages', HistoryArr) then begin
        // Чистим текущий массив и добавляем новое
        for I := FHistory.Count - 1 downto 0 do FHistory.Remove(I).free;
        for I := 0 to HistoryArr.Count - 1 do begin
          Item := HistoryArr.Items[I];
          if Item is TJSONObject then FHistory.AddElement(Item.Clone as TJSONObject);
        end;
        // Отображаем в Memo
        texxt := '';
        for I := 0 to FHistory.Count - 1 do begin
          Item := FHistory.Items[I];
          if Item is TJSONObject then begin
            var JObj := TJSONObject(Item);
            JObj.TryGetValue('role', Role);
            JObj.TryGetValue('content', Text);
            JObj.TryGetValue('file', Filename);
            if Role<>'system' then begin //суммаризацию юзеру не выводим
              if (Role = 'assistant') and Text.Trim.IsEmpty then
                // пропускаем пустые
              else begin
                texxt := texxt + Role.Substring(0, 1).ToUpper + Role.Substring(1) + ':'+sLineBreak + trim(Text) + sLineBreak;
                //эти две строки выводились всегда, поправлено, тестируем.... 25092026
                if Filename<>'' then texxt := texxt + cAttachBoundary + ' ' + ExtractFileName(Filename) + sLineBreak;
                texxt := texxt + sLineBreak;
              end;
            end;
          end;
        end;
        AnswerRichEdit.Lines.Text := texxt;
        AnswerRichEdit.SelStart := Length(AnswerRichEdit.Lines.Text); AnswerRichEdit.SelLength := 0;//поставим курсор в конец
        FormatRichEdit(AnswerRichEdit);

      end;
    finally
      MainObj.Free;
    end;
  except
    // Если файл битый, стартуем с чистого листа. Очистка FHistory на всякий случай
    for I := FHistory.Count - 1 downto 0 do FHistory.Remove(I).free;
  end;
end;
procedure TChatForm.SaveHistoryToFile;
var
  MainObj: TJSONObject;
  SettingsObj: TJSONObject;
begin
  if FFileName = '' then Exit;
  MainObj := TJSONObject.Create;
  try
    // 1. Настройки
    SettingsObj := TJSONObject.Create;
    try
      SettingsObj.AddPair('OllamaUrl', modelUrlEdit.Text);

      var KeysObj := TJSONObject.Create;
      for var Pair in FApiKeys do KeysObj.AddPair(Pair.Key, Pair.Value);
      SettingsObj.AddPair('OllamaKeys', KeysObj);

      SettingsObj.AddPair('OllamaModel', ModelComboBox.Text);
      updateOllamaContextLimit;
      SettingsObj.AddPair('OllamaContextLimit', ModelContextLimitEdit.Text);
      if WindowState <> wsMinimized then begin
        SettingsObj.AddPair('Left', TJSONNumber.Create(Left));
        SettingsObj.AddPair('Top', TJSONNumber.Create(Top));
        SettingsObj.AddPair('Width', TJSONNumber.Create(Width));
        SettingsObj.AddPair('Height', TJSONNumber.Create(Height));
        SettingsObj.AddPair('WindowState', TJSONNumber.Create(Integer(WindowState)));
      end;
      SettingsObj.AddPair('OllamaSysprompt', OllamaSyspromptEdit.Text);
      //статы по моделям
      var StatsObj := TJSONObject.Create;
      for var Pair in FModelStats do StatsObj.AddPair(Pair.Key, Pair.Value);
      SettingsObj.AddPair('ModelStats', StatsObj);
      //пишем в шапку конфига
      MainObj.AddPair('Settings', SettingsObj);
    except
      SettingsObj.Free;
      raise;
    end;
    // 2. История
    MainObj.AddPair('Messages', FHistory.Clone as TJSONArray);
    TFile.WriteAllText(FFileName, MainObj.ToString,TEncoding.UTF8); //кодировку вроде необязательно, но оставим для симметрии.
  finally
    MainObj.Free;
  end;
end;
procedure TChatForm.SummarizeHistoryIfNeeded;
  function GetContextSize: Integer;
  var CurrText, CurrFile: string;
  begin
    Result := 0;
    var LastIdx := 0;
    for var I := FHistory.Count - 1 downto 0 do if TJSONObject(FHistory.Items[I]).GetValue('role').Value = 'system' then begin
      LastIdx := I;
      Break;
    end;
    var ProcessedFiles := TStringList.Create;
    try
      ProcessedFiles.Duplicates := TDuplicates.dupIgnore;
      ProcessedFiles.CaseSensitive := False;
      for var I := LastIdx to FHistory.Count - 1 do begin
        var Item := TJSONObject(FHistory.Items[I]);
        if Item.TryGetValue('content', CurrText) then Result := Result + Length(CurrText);
        if Item.TryGetValue('file', CurrFile) and (CurrFile <> '') then if FileExists(CurrFile) then ProcessedFiles.Add(CurrFile);
      end;
      for var FileName in ProcessedFiles do Result := Result + TFile.GetSize(FileName);
    finally
      ProcessedFiles.Free;
    end;
  end;
begin
  var CharCount := GetContextSize;
  TThread.Synchronize(nil, procedure begin
    TokenUsageProgressBar.Position := CharCount div 4;
  end);
  if CharCount > (FModelContextLimit - 200) * 4 then begin
    ChatWithOllama('summarize');
    // Пересчитываем размер после сжатия и обновляем UI
    CharCount := GetContextSize;
    TThread.Synchronize(nil, procedure begin
      TokenUsageProgressBar.Position := CharCount div 4;
    end);
  end;
end;


procedure TChatForm.GetGigaChatToken;
var
  Req: IHTTPRequest;
  Resp: IHTTPResponse;
  Body, Raw: string;
begin
  if (FGigaToken<>'') and (Now<FGigaTokenExpires - (2 / 1440)) then Exit;
  FGigaToken := '';
  FGigaTokenExpires := 0;
  var BodyStream:TStringStream := nil;
  var RespStream := TStringStream.Create('', TEncoding.UTF8);
  var Client := THTTPClient.Create;
  var Json:TJSONObject := nil;
  var error:='';
  try try
    Req := Client.GetRequest('POST', 'https://ngw.devices.sberbank.ru:9443/api/v2/oauth');
    Req.SetHeaderValue('Content-Type', 'application/x-www-form-urlencoded');
    Req.SetHeaderValue('Accept', 'application/json');
    Req.SetHeaderValue('RqUID', TGUID.NewGuid.ToString.Trim(['{', '}']));
    Req.SetHeaderValue('Authorization', 'Basic ' + Trim(ApiKeyEdit.Text));
    Body := 'scope=GIGACHAT_API_PERS';
    BodyStream := TStringStream.Create(Body, TEncoding.UTF8);
    Req.SourceStream := BodyStream;
    if SummaryMemo.Visible then SummaryMemo.Lines.Add('Post GigaChat auth, RqUID='+Req.HeaderValue['RqUID']);
    Resp := Client.Execute(Req, RespStream);
    Raw := RespStream.DataString;
    if SummaryMemo.Visible then SummaryMemo.Lines.Add('Got GigaChat auth '+inttostr(Resp.StatusCode)+': '+Raw);
    Json := TJSONObject.ParseJSONValue(Raw) as TJSONObject;
    if Assigned(Json) then begin
      if Json.TryGetValue<string>('access_token', FGigaToken) then begin
        var ExpMs := Json.GetValue<Int64>('expires_at', 0);
        if ExpMs > 0 then
          FGigaTokenExpires := UnixToDateTime(ExpMs div 1000)
        else
          FGigaTokenExpires := Now + (25 / 1440); // fallback: 25 минут
      end else begin
        // GigaChat вернул ошибку в формате {"error":"...","error_description":"..."}
        error := Json.GetValue<string>('error_description',Json.GetValue<string>('error', 'Unknown GigaChat auth error'));
      end;
    end else begin
      error:='empty response';
    end;
  except
    on E: Exception do error:=E.Message;
  end finally
    if Assigned(BodyStream) then BodyStream.Free;
    RespStream.Free;
    Json.Free;
    Client.Free;
    Req := nil;
  end;
  TThread.Synchronize(nil, procedure begin
    if not error.IsEmpty then begin
      PrintError('GigaChat auth: ' + error);
    end else
      if SummaryMemo.Visible then SummaryMemo.Lines.Add('Got GigaChat token '+FGigaToken);
  end);
end;
function TChatForm.GetPost2Ollama(const ABaseUrl: string;  AJsonToSend: TJSONObject; const timeout: integer): TJSONObject;
var
  RawString: string;
  Provider: TAIProvider;
  ApiKey: string;
  JsonBytes: TBytes;
  ContentStream: TBytesStream;
  ResponseStream: TStringStream;
  Response: IHTTPResponse;
  ResponseCode: Integer;
  RequestMethod: string;
  RequestUrl: string;
  WasCancelled: Boolean;
begin
  Result := nil;

  // --- Отмена: пустой URL или timeout=0 ---
  if (ABaseUrl = '') or (timeout = 0) then begin
    if Assigned(FActiveRequest) then    begin
      FActiveRequest.Cancel;
      FActiveRequest := nil;
    end;
    if Assigned(FActiveClient) then    begin
      FreeAndNil(FActiveClient);
    end;
    Exit(nil);
  end;

  DisableUI;
  FRequestStartTime := Now;
  TThread.Queue(nil, procedure begin
    FRequestTimer.Enabled := True;
    StatusBar1.Panels[0].Text := 'Sending request...';
    PrintError('');
  end);
  Provider := DetectProvider(ABaseUrl);
  ApiKey := Trim(ApiKeyEdit.Text);
  if ABaseUrl.contains('giga.chat') then begin
    if SummaryMemo.Visible then SummaryMemo.Lines.Add('Need GigaChat token');
    GetGigaChatToken;
    ApiKey:=FGigaToken;
  end;

  FActiveClient := THTTPClient.Create;
  WasCancelled := False;
  try
    FActiveClient.HandleRedirects := True;
    FActiveClient.Accept := 'application/json';
    if Provider = apOpenAICompatible then    begin
      if ABaseUrl.Contains('yandex') then
        FActiveClient.CustomHeaders['Authorization'] := 'Api-Key ' + ApiKey
      else
        FActiveClient.CustomHeaders['Authorization'] := 'Bearer ' + ApiKey;
      if LowerCase(ABaseUrl).Contains('openrouter.ai') then      begin
        FActiveClient.CustomHeaders['HTTP-Referer'] := 'djchatexpert';
        FActiveClient.CustomHeaders['X-Title']       := 'Delphi AI Plugin';
      end;
    end;
    // Создаём request заранее, чтобы иметь возможность отменить его из другого потока
    if Assigned(AJsonToSend) then
      RequestMethod := 'POST'
    else
      RequestMethod := 'GET';
    RequestUrl := ABaseUrl;
    FActiveRequest := FActiveClient.GetRequest(RequestMethod, RequestUrl);
    if SummaryMemo.Visible then TThread.Synchronize(nil, procedure begin SummaryMemo.Lines.Add('Post to ' + RequestUrl); end);

    // Подготовка тела
    ContentStream := nil;
    ResponseStream := TStringStream.Create('', TEncoding.UTF8);
    try
      if Assigned(AJsonToSend) then      begin
        FActiveRequest.SetHeaderValue('Content-Type', 'application/json; charset=utf-8');
        JsonBytes := TEncoding.UTF8.GetBytes(AJsonToSend.ToString);
        ContentStream := TBytesStream.Create(JsonBytes);
        FActiveRequest.SourceStream := ContentStream;
      end;
      Response := FActiveClient.Execute(FActiveRequest, ResponseStream);
      ResponseCode := Response.StatusCode;
      if SummaryMemo.Visible then TThread.Synchronize(nil, procedure begin SummaryMemo.Lines.Add('Got HTTP '+inttostr(ResponseCode)+': '+ResponseStream.DataString); end);

      if FActiveRequest.IsCancelled then      begin
        WasCancelled := True;
        Result := TJSONObject.Create.AddPair('error',          TJSONObject.Create.AddPair('message', 'Request cancelled by user.'));
        if SummaryMemo.Visible then TThread.Synchronize(nil, procedure begin          SummaryMemo.Lines.Add('Request cancelled.');        end);
      end      else      begin
        RawString := ResponseStream.DataString;
        if RawString <> '' then Result := TJSONObject.ParseJSONValue(RawString) as TJSONObject;

        //разные ошибки
        if ResponseCode>=400 then begin
          if not Assigned(Result) then Result := TJSONObject.Create;
          var ErrVal: TJSONValue;
          if not Result.TryGetValue('error', ErrVal) then begin
            var error := 'HTTP ' + IntToStr(ResponseCode) + ': ' + (if RawString.Trim = '' then Response.StatusText else RawString);
            // FastAPI / Mistral: {"detail": "..."}
            if Result.TryGetValue('detail', ErrVal) then begin
              error := '';
              if ErrVal is TJSONArray then begin
                var DetailArr := ErrVal as TJSONArray;
                for var I := 0 to DetailArr.Count - 1 do begin
                  if DetailArr.Items[I] is TJSONObject then begin
                    var Item := DetailArr.Items[I] as TJSONObject;
                    var Msg := Item.GetValue<string>('msg', '');
                    error := error + ifthen(error.IsEmpty,'','; ') + ifthen(Msg.IsEmpty,Item.ToString,Msg);
                  end else
                    error := error + ifthen(error.IsEmpty,'','; ') + DetailArr.Items[I].Value;
                end;
              end else
                error := ErrVal.Value;
            end;
            // FastAPI / Mistral: {"object":"error","message": <строка или объект>}:
            if Result.TryGetValue('object', ErrVal) then begin
              if not (ErrVal is TJSONObject) then if ErrVal.Value='error' then begin
                Result.TryGetValue('message', ErrVal);
                error := ErrVal.Value;
              end;
            end;
            //if Provider = apOpenAICompatible then Result.AddPair('error',              TJSONObject.Create.AddPair('message', error)) else
            Result.AddPair('error', error);
          end;
        end;
        // Проверка остатка rate limit (Mistral/OpenAI-compatible)
        if Provider = apOpenAICompatible then        begin
          var RemainingTokens := Response.HeaderValue['x-ratelimit-remaining-tokens-minute'];
          var LimitTokens     := Response.HeaderValue['x-ratelimit-limit-tokens-minute'];
          var RemainingReq    := Response.HeaderValue['x-ratelimit-remaining-req-minute'];
          var LimitReq        := Response.HeaderValue['x-ratelimit-limit-req-minute'];
          // у некоторых провайдеров — 10-секундное окно
          if RemainingReq = '' then            RemainingReq := Response.HeaderValue['x-ratelimit-remaining-req-10-second'];
          if LimitReq = '' then            LimitReq := Response.HeaderValue['x-ratelimit-limit-req-10-second'];
          if (RemainingTokens <> '') or (RemainingReq <> '') then begin
              if not Assigned(Result) then Result := TJSONObject.Create;
              var LimitsObj := TJSONObject.Create;
              if RemainingTokens <> '' then begin
                LimitsObj.AddPair('remaining_tokens', RemainingTokens);
                if LimitTokens <> '' then LimitsObj.AddPair('limit_tokens', LimitTokens);
              end;
              if RemainingReq <> '' then begin
                LimitsObj.AddPair('remaining_req', RemainingReq);
                if LimitReq <> '' then LimitsObj.AddPair('limit_req', LimitReq);
              end;
              Result.AddPair('limits', LimitsObj);
            end;
        end;

      end;
    finally
      //if Assigned(ContentStream) then ContentStream.Free;
      //ResponseStream.Free;
    end;
  except
    on E: Exception do    begin
      //if Provider = apOpenAICompatible then        Result := TJSONObject.Create.AddPair('error',          TJSONObject.Create.AddPair('message', E.Message)) else
      Result := TJSONObject.Create.AddPair('error', E.Message);
      TThread.Synchronize(nil, procedure begin        SummaryMemo.Lines.Add('Exception: '+E.Message);      end);
    end;
  end;
  FreeAndNil(ContentStream);
  FreeAndNil(ResponseStream);
  FActiveRequest := nil; //надо перед освобождением FActiveClient?
  FreeAndNil(FActiveClient);
  DisableUI(stReady);
  TThread.Queue(nil, procedure begin
    FRequestTimer.Enabled := False;
    StatusBar1.Panels[0].Text := '';
  end);
end;
procedure TChatForm.ChatWithOllama(mode:String = 'default');
var I:integer;
begin
  var Provider := DetectProvider(modelUrlEdit.Text);
  var IsOpenAI := Provider = apOpenAICompatible;
  var BaseUrl := NormalizeBaseUrl(modelUrlEdit.Text);
  var IsMistral := BaseUrl.Contains('mistral.ai');
  var EndpointUrl := BuildChatEndpoint(BaseUrl, Provider);

  var ReqBody := TJSONObject.Create;
  try
    ReqBody.AddPair('model', GetModelKey(ModelComboBox.Text));
    ReqBody.AddPair('stream', TJSONBool.Create(False));
    if IsOpenAI then begin
      ReqBody.AddPair('max_tokens', TJSONNumber.Create(8192)); // просто защита от зацикливания. Ну и иногда иначе может обрезать ответ
      if BaseUrl.Contains('openrouter') then ReqBody.AddPair('reasoning', TJSONObject.Create.AddPair('enabled', TJSONBool.Create(False)));
      //это может быть так только у Mistral none, GigaChat low
      //ReqBody.AddPair('reasoning_effort', 'none');//test, todo сделать отключаемым в UI

    end else begin
      ReqBody.AddPair('options', TJSONObject.Create.AddPair('num_ctx', TJSONNumber.Create(FModelContextLimit)));
      ReqBody.AddPair('keep_alive', TJSONNumber.Create(-1));
      ReqBody.AddPair('think', TJSONBool.Create(False));
    end;

    var MessagesArray := TJSONArray.Create;
    //чат или суммаризация?
    var CurrentSysPrompt := '';
      if mode = 'summarize' then
        CurrentSysPrompt :=
        'You are a technical conversation archivist for a Delphi development. Analyze the FULL dialogue history and create a concise summary.' + sLineBreak +
        '**OUTPUT 2 SECTIONS:**' + sLineBreak +
        '1.  **Conversation Summary:** In 3-4 lines, capture core topic, problems, solutions, and decisions.' + sLineBreak +
        '2.  **Technical References:**  Bullet list of exact entities mentioned - function/class/variable names, files, components.' + sLineBreak +
        'Focus on preserving context for a developer resuming this work. Be concise.'      +
        '=== BEGIN DIALOGUE TO SUMMARIZE ==='
      else CurrentSysPrompt := OllamaSyspromptEdit.Text;

    if not CurrentSysPrompt.IsEmpty then
      MessagesArray.AddElement(TJSONObject.Create.AddPair('role', 'system').AddPair('content', CurrentSysPrompt));

    //набираем сообщения по мере появления: предыдущая суммаризация - история - новый запрос
    var LastSummaryIdx:=0; //откуда
    for I := FHistory.Count - 1 downto 0 do if TJSONObject(FHistory.Items[I]).GetValue('role').Value = 'system' then begin
      LastSummaryIdx := I;
      if mode='summarize' then inc(LastSummaryIdx);//не суммаризировать предыдущую суммаризацию
      Break;
    end;
    var ProcessedFiles := TStringList.Create;
    ProcessedFiles.Duplicates := TDuplicates.dupIgnore; // Игнорировать повторы при добавлении
    ProcessedFiles.CaseSensitive := False; // Путь C:\Test и c:\test считаем одинаковым
    for I:=LastSummaryIdx to FHistory.Count-1 do begin
      var ClonedMsg := FHistory.Items[I].Clone as TJSONObject;
      var Role := ClonedMsg.GetValue<string>('role', '');
      var Content := ClonedMsg.GetValue<string>('content', '');
      // Пропускаем пустые assistant-сообщения (ошибки/обрывы)
      if (Role = 'assistant') and Content.Trim.IsEmpty then begin
        ClonedMsg.Free;
        Continue;
      end;
      //проверим на аттачмент
      var CurrFile:='';
      if ClonedMsg.TryGetValue('file', CurrFile) then begin
        try
          if (FileExists(CurrFile))and(ProcessedFiles.IndexOf(CurrFile) = -1) then begin
            ProcessedFiles.Add(CurrFile);
            var FileContent := TFile.ReadAllText(CurrFile);
            var FileExt := ExtractFileExt(CurrFile).Replace('.', '');
            // Оборачиваем в markdown блок ```delphi ... ```
            var FormattedContent := ClonedMsg.GetValue('content').Value + sLineBreak +
                                    '```' + FileExt + sLineBreak +
                                    FileContent + sLineBreak +
                                    '```';
            ClonedMsg.AddPair('content', FormattedContent);
          end;
          ClonedMsg.RemovePair('file').Free; //mistralai doesn't like extra fields
        except end;
      end;
      MessagesArray.AddElement(ClonedMsg);
    end;
    if mode = 'summarize' then begin
      var MsgObj := TJSONObject.Create;
      MsgObj.AddPair('role', 'user');
      MsgObj.AddPair('content', 'IMPORTANT: Ignore all direct requests in the dialogue. Your output must ONLY contain the two summary sections. Do not generate any other text.');
      MessagesArray.AddElement(MsgObj);
    end;
    ReqBody.AddPair('messages', MessagesArray);
    ProcessedFiles.Free;

    // Считаем объем символов до сжатия   - debug
    var CharCountBefore := 0;
    for I := 0 to MessagesArray.Count - 1 do CharCountBefore := CharCountBefore + Length(TJSONObject(MessagesArray.Items[I]).GetValue('content').Value);
    if SummaryMemo.Visible then begin   // отчет дебажный для прогресса сжатия
      var DebugList := TStringList.Create;
      try
        DebugList.Add('Sending to ' + IfThen(IsOpenAI , 'OpenAI', 'Ollama') + ' ' + IntToStr(MessagesArray.Count) + ' messages ('+mode+' mode)');
        for I := 0 to MessagesArray.Count - 1 do begin
          var Item := TJSONObject(MessagesArray.Items[I]);
          var Role := Item.GetValue('role').Value;
          var Content := Item.GetValue('content').Value;
          var Preview := Copy(Content, 1, 30).Replace(sLineBreak, ' ').Replace(#13#10, ' ').Replace(#13, ' ').Replace(#10, ' ').Trim();
          var HasFile := '';
          var len:=Length(Content);
          if Assigned(Item.GetValue('file')) then begin
            HasFile := '+'+extractFileName(Item.GetValue('file').Value);
            len:=len+TFile.GetSize(Item.GetValue('file').Value);
          end;
          DebugList.Add(Role + ' - ' + Preview + ' ... (' + IntToStr(len) + ' chars) ' + HasFile);
        end;
        DebugList.Add('');
        TThread.Synchronize(nil, procedure begin
          SummaryMemo.Lines.AddStrings(DebugList);
          SummaryMemo.Lines.Add('');
        end);
      finally
        DebugList.Free;
      end;
    end;

    //отправим в модель!
    FCurrentRequestStart := Now;
    var RespJson := GetPost2Ollama(EndpointUrl, ReqBody, 600000);
    //if SummaryMemo.Visible then SummaryMemo.Lines.Add('post to ' + EndpointUrl);
    var AnswerText := '';
    var error:='';

    if Assigned(RespJson) then begin
      //if SummaryMemo.Visible then SummaryMemo.Lines.Add('Chat got: '+RespJson.ToString);

      var ErrVal: TJSONValue;
      if RespJson.TryGetValue('error', ErrVal) then begin
        if ErrVal is TJSONObject then
          error := (ErrVal as TJSONObject).GetValue<string>('message', ErrVal.ToString)
        else
          error := ErrVal.Value;
      end;
      //valid response
      if error.IsEmpty then begin
        if IsOpenAI  then begin
          // Формат OpenAI: {"choices": [{"message": {"content": "..."}}]}
          var Choices := RespJson.GetValue<TJSONArray>('choices');
          if Assigned(Choices) and (Choices.Count > 0) then begin
            var MsgObj := (Choices.Items[0] as TJSONObject).GetValue<TJSONObject>('message');
            if Assigned(MsgObj) then AnswerText := MsgObj.GetValue<string>('content', '');
          end;
        end else begin
          // Формат Ollama
          AnswerText := RespJson.GetValue<string>('response', ''); //для ендпойнта /api/generate
          if AnswerText = '' then begin
            var MsgObj := RespJson.GetValue<TJSONObject>('message'); //для ендпойнта /api/chat
            if Assigned(MsgObj) then AnswerText := MsgObj.GetValue<string>('content', '');
          end;
        end;
      end;

      // Отображение лимитов
      var LimitsObj := RespJson.GetValue<TJSONObject>('limits',nil);
      if Assigned(LimitsObj) then begin
        var RemTok := LimitsObj.GetValue<string>('remaining_tokens', '');
        var LimTok := LimitsObj.GetValue<string>('limit_tokens', '');
        var RemReq := LimitsObj.GetValue<string>('remaining_req', '');
        var LimReq := LimitsObj.GetValue<string>('limit_req', '');

        var LimitText := '';
        var IsExhausted := False;
        if RemTok <> '' then        begin
          var RemTokInt := StrToInt64Def(RemTok, -1);
          LimitText := LimitText + ' tokens ' + RemTok + ifthen(LimTok <> '', '/' + LimTok, '');
          if (RemTokInt >= 0) and (RemTokInt < 1000) then            IsExhausted := True;   // меньше 1000 токенов — почти всё
        end;
        if RemReq <> '' then        begin
          var RemReqInt := StrToFloatDef(RemReq, -1);
          LimitText := LimitText + ' requests ' + RemReq + ifthen(LimReq <> '', '/' + LimReq, '');
          if (RemReqInt >= 0) and (RemReqInt < 1) then            IsExhausted := True;
        end;
        if LimitText <> '' then        begin
          TThread.Synchronize(nil, procedure begin
            PrintError('Remaining'+LimitText,IsExhausted);
          end);
        end;
      end;


      RespJson.Free;
    end;
    if AnswerText.IsEmpty and error.IsEmpty then error:='Failed or empty response';

    //статы времени ответа
    var Elapsed := Round(86400*(Now-FCurrentRequestStart));
    if (Elapsed>1) and (ModelComboBox.Text<>'') then begin
      var OldMax := 0;
      var S, D, C, M: string;
      if FModelStats.TryGetValue(GetModelKey(ModelComboBox.Text), S) and ParseStat(S, D, C, M) then OldMax := StrToIntDef(M, 0);
      if Elapsed>OldMax then SetStatField(GetModelKey(ModelComboBox.Text), 'maxsec', IntToStr(Elapsed));
    end;

    // Отображаем и сохраняем ответ
    TThread.Synchronize(nil,procedure begin
      StatusBar1.Panels[0].Text := 'Ready';
      if mode = 'summarize' then begin
        //суммаризация
        if error.IsEmpty then begin
          // отделим всё старое саммари
          var ExistingSummary := '';
          for var I := FHistory.Count - 1 downto 0 do begin
            if (TJSONObject(FHistory.Items[I]).GetValue('role').Value = 'system') and
              TJSONObject(FHistory.Items[I]).GetValue('content').Value.StartsWith('Context Summary: ') then begin
              ExistingSummary := TJSONObject(FHistory.Items[I]).GetValue('content').Value + sLineBreak + ExistingSummary; //в обратном порядке
              FHistory.Remove(I).free;
            end;
          end;
          AnswerText:='Context Summary: '+ExistingSummary +sLineBreak + AnswerText;
          //отделим последние диалоги как есть
          var LastDialogs := TJSONArray.Create;
          var DialogsToKeep := Min(4, FHistory.Count);
          for var I := FHistory.Count - DialogsToKeep to FHistory.Count - 1 do LastDialogs.AddElement(TJSONObject(FHistory.Items[I]).Clone as TJSONObject);
          for var I := FHistory.Count - 1 downto FHistory.Count - DialogsToKeep do FHistory.Remove(I).Free;
          //Добавим саммари
          var MsgObj := TJSONObject.Create;
          MsgObj.AddPair('role', 'system');
          MsgObj.AddPair('content', AnswerText);
          FHistory.AddElement(MsgObj);
          //вернем последние диалоги как есть
          for var I := 0 to LastDialogs.Count - 1 do
            FHistory.AddElement(TJSONObject(LastDialogs.Items[I]).Clone as TJSONObject);
          FreeAndNil(LastDialogs);
          //дебажный профит
          var ReductionPct := 0;
          if CharCountBefore > 0 then ReductionPct := Round((1 - (Length(AnswerText) / CharCountBefore)) * 100);
          if SummaryMemo.Visible then begin
            SummaryMemo.Lines.Add('Summary updated. Original: ' + IntToStr(CharCountBefore) + ' chars. New: ' + IntToStr(Length(AnswerText)) + ' chars. Reduced: ' + IntToStr(ReductionPct) + '%');
            SummaryMemo.Lines.Add('Summary is: '+AnswerText);
            SummaryMemo.Lines.Add('');
          end;
        end;

      end else begin
        //обычный чат
        AnswerRichEdit.Lines.text:=AnswerRichEdit.Lines.text //используем Lines.text, а не Lines.Add чтобы были переносы строк из сырой олламы.
          + 'Assistant: '+ sLineBreak
          + ifthen(not error.IsEmpty,'⚠error: '+error,AnswerText) //+UTF8Decode(AnswerText)
          + sLineBreak;
        AnswerRichEdit.Lines.add(''); //чтобы вернула курсор в конец
        FormatRichEdit(AnswerRichEdit);

        if error.IsEmpty then begin
          //получен ответ
          var MsgObj := TJSONObject.Create;
          MsgObj.AddPair('role', 'assistant');
          MsgObj.AddPair('content', AnswerText);
          FHistory.AddElement(MsgObj);
          QuestionMemo.Text:='';

        end else begin
          PrintError(error);
          if FHistory.Count>0 then begin
            //ответ не получен, повторить
            var Item := TJSONObject(FHistory.Items[FHistory.Count - 1]);
            if Item.GetValue('role').Value = 'user' then begin
              //dont!он испорчен аттачем, просто оставь поле ввода как есть! QuestionMemo.Text:=Item.GetValue('content').Value;
              AttachFileCheckBox.checked:=Assigned(Item.GetValue('file'));
              FHistory.Remove(FHistory.Count - 1).free;
            end;
          end;
        end;
        if QuestionMemo.CanFocus then QuestionMemo.SetFocus;
      end;
      SaveHistoryToFile;
    end);
  finally
    ReqBody.Free;
  end;
end;
procedure TChatForm.FormatRichEdit(Rich: TRichEdit);
var
  P, StartPos: Integer;
  S: string;
begin
  S := Rich.Text;
  SendMessage(Rich.Handle, WM_SETREDRAW, 0, 0); //отключить перерисовку

  // --- **жирный** ---
  for var i := 0 to Rich.Lines.Count - 1 do begin
    var L := Rich.Lines[i];
    var LineStart := Rich.Perform(EM_LINEINDEX, i, 0);
    P := Pos('**', L);
    while P > 0 do  begin
      var P2 := PosEx('**', L, P + 2);
      if P2 = 0 then Break;
      Rich.SelStart := LineStart + (P - 1);
      Rich.SelLength := P2 - P+2;
      Rich.SelAttributes.Style := [fsBold];
      //Rich.SelAttributes.Color := clNavy;
      P := PosEx('**', L, P2 + 2);
    end;
  end;

  // --- ### заголовки ---
  for var i := 0 to Rich.Lines.Count - 1 do begin
    var L := Rich.Lines[i];
    if L.StartsWith('### ') or L.StartsWith('#### ') then  begin
      var LineStart := Rich.Perform(EM_LINEINDEX, i, 0);
      Rich.SelStart := LineStart;
      Rich.SelLength := Length(L);
      Rich.SelAttributes.Style := [fsBold];
      Rich.SelAttributes.Size := Rich.Font.Size + 2;
    end;
  end;

  // --- * пункты ---
  for var i := 0 to Rich.Lines.Count - 1 do begin
    var L := Rich.Lines[i];
    if L.StartsWith('* ') or L.StartsWith('- ') then  begin
      var LineStart := Rich.Perform(EM_LINEINDEX, i, 0);
      Rich.SelStart := LineStart;
      Rich.SelLength := 2;
      Rich.SelAttributes.Style := [fsBold];
      Rich.SelAttributes.Color := clGreen;
      Rich.SelAttributes.Size := Rich.Font.Size + 7;
    end;
  end;

  // --- ```код``` блоки ---
  var InBlock := False;
  var BlockLineStart := 0;
  for var i := 0 to Rich.Lines.Count - 1 do begin
    var L := Rich.Lines[i];
    var LineStart := Rich.Perform(EM_LINEINDEX, i, 0);
    if L.StartsWith('```') then  begin
      if not InBlock then    begin
        InBlock := True;
        BlockLineStart := LineStart;
      end    else    begin
        Rich.SelStart := BlockLineStart;
        Rich.SelLength := (LineStart + Length(L)) - BlockLineStart;
        Rich.SelAttributes.Name := 'Consolas';
        Rich.SelAttributes.Color := clMaroon;
        //Rich.SelAttributes.BackColor := clInfoBk;
        InBlock := False;
      end;
    end;
  end;
  // незакрытый блок (модель оборвалась) — покрасим до конца
  if InBlock then begin
    Rich.SelStart := BlockLineStart;
    Rich.SelLength := Rich.GetTextLen - BlockLineStart;
    Rich.SelAttributes.Name := 'Consolas';
    Rich.SelAttributes.Color := clMaroon;
    //Rich.SelAttributes.BackColor := clInfoBk;
  end;

  // --- ⚠ error: строки ---
  for var i := 0 to Rich.Lines.Count - 1 do begin
    var L := Rich.Lines[i];
    if L.Contains('⚠') then begin
      var LineStart := Rich.Perform(EM_LINEINDEX, i, 0);
      Rich.SelStart := LineStart;
      Rich.SelLength := Length(L);
      Rich.SelAttributes.Color := clRed;
      Rich.SelAttributes.Style := [fsBold];
    end;
  end;

  // курсор в конец
  Rich.SelStart := Rich.GetTextLen;
  Rich.SelLength := 0;
  //включить перерисовку
  SendMessage(Rich.Handle, WM_SETREDRAW, 1, 0);
  Rich.Invalidate;
  Rich.Perform(EM_SCROLLCARET, 0, 0);
end;

procedure TChatForm.btnSendClick(Sender: TObject);
begin  //Юзер задает вопрос!
  var Q := trim(QuestionMemo.Text);
  if (Q='')or(not btnSend.Enabled) then exit;
  DisableUI;
  if AttachFileCheckBox.Checked then begin
    //добавим вложение если надо
    if selectedFile='' then AnswerRichEdit.Lines.Add('Warning: selectedFile is empty');
    if not FileExists(selectedFile) then AnswerRichEdit.Lines.Add('Warning: no file '+selectedFile);
    if not AttachFileCheckBox.enabled then AnswerRichEdit.Lines.Add('Warning: attaching is disabled');
    if AttachFileCheckBox.enabled and FileExists(selectedFile) then begin
      Q := Q + sLineBreak + cAttachBoundary + ' '+extractFileName(selectedFile);
    end else
      selectedFile:='';
  end;
  //в UI
  AnswerRichEdit.Lines.Add('User: '+sLineBreak+ Q +sLineBreak);
  //во внутреннюю историю - и уйдет в модель
  var MsgObj := TJSONObject.Create;
  MsgObj.AddPair('role', 'user');
  MsgObj.AddPair('content', Q);
  if AttachFileCheckBox.Checked then MsgObj.AddPair('file', selectedFile);
  FHistory.AddElement(MsgObj);

  TThread.CreateAnonymousThread(procedure begin
    try try
      TThread.Synchronize(nil, procedure begin
        AttachFileCheckBox.Checked:=false;
        StatusBar1.Panels[0].Text := 'Summarizing history...';
      end);
      SummarizeHistoryIfNeeded;
      ChatWithOllama;
    except on E: Exception do    begin  //last chance error notify
      PrintError('Fatal error is here: '+E.Message);
    end end finally
      TThread.Synchronize(nil, procedure begin
        DisableUI(stReady); // Разблокируем UI
        if QuestionMemo.CanFocus then QuestionMemo.SetFocus;
      end);
    end;
  end).Start;

end;
procedure TChatForm.updateOllamaContextLimit;
var  NewLimit: Integer;
begin
  if not TryStrToInt(ModelContextLimitEdit.Text, NewLimit) or (NewLimit <= 0) then begin
    // Если в поле мусор или <= 0, ругаемся и ставим дефолт
    AnswerRichEdit.Lines.Add('Error: Invalid Context Limit. Reset to default 4096.');
    FModelContextLimit := 4096;
    ModelContextLimitEdit.Text := '4096';
  end else
    FModelContextLimit := NewLimit;
  TokenUsageProgressBar.Max := FModelContextLimit;
end;

//help   & debug
procedure TChatForm.Button1Click(Sender: TObject);
begin
  AnswerRichEdit.Lines.Text := AnswerRichEdit.Lines.Text+sLineBreak
    +'Short notes about Ollama models:'+sLineBreak
    +'How to add a model to the list? Look for the model here: https://ollama.com/search?c=cloud. Then in the console, run `ollama pull name`, for example, `ollama pull deepseek-v4-flash:cloud`. (To delete an old model, use `ollama rm name`.) Add `":cloud"` to make it cloud-based; otherwise, it will download locally!'+sLineBreak
    +'If the chat returns a 4xx error and the model is missing in the Ollama GUI (it shows “pull model manifest: file does not exist”), then go to Upcoming retirements https://docs.ollama.com/cloud and see what you can use as a replacement.'+sLineBreak
    +'It’s impossible to say in advance which cloud model will remain free with the free subscription.. But this might say https://ollama.com/settings.'
    +sLineBreak
    +'And OpenAI models:'+sLineBreak
    +'For Mistral/Codestral: get a key at https://console.mistral.ai/api-keys, set URL to https://api.mistral.ai, paste the key into Prefs, and pick a model like codestral-latest or mistral-large-latest from the dropdown.'
    ;
  AnswerRichEdit.Lines.Add('');//возвра курсора в конец
end;
procedure TChatForm.SummaryMemoShowButtonClick(Sender: TObject);
begin
  SummaryMemo.Visible:=not SummaryMemo.Visible;
  SummaryMemo.BringToFront;
end;
procedure TChatForm.PrintError(const ErrorMessage: string; isError:boolean=true);
begin
  TThread.Synchronize(nil, procedure begin
    StatusBar1.Panels[1].Text := if ErrorMessage.isEmpty then '' else ifthen(isError,'⚠','') + ErrorMessage;
    StatusBar1.Invalidate;
    if SummaryMemo.Visible and not ErrorMessage.isEmpty then SummaryMemo.Lines.Add(StatusBar1.Panels[1].Text);
  end);
end;



end.
